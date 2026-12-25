// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show ln2, log;
import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/delta.dart';
import '../algorithms/fse.dart';
import '../algorithms/huffman.dart';
import '../core/format.dart';
import 'plan.dart';

/// Blocks below this size skip entropy coding: its table and headers
/// outweigh what it saves.
const entropyMinimum = 4096;

/// Columns of a split block, whose graph the block already pays for, are
/// entropy coded from this size.
const columnEntropyMinimum = 1024;

// The longest code, the default of Meta's encoder: codes up to 12 bits
// decode, but need a table twice as large.
const _maxBits = 11;

// The leading bytes that bound the size Huffman could reach.
const _sampleSize = 4096;

/// The number of times each byte value occurs in [src].
Uint32List byteCounts(Uint8List src) {
  // Two tables, so that a run of one byte does not wait on its own count.
  final a = Uint32List(256), b = Uint32List(256);
  var i = 0;
  for (; i + 1 < src.length; i += 2) {
    a[src[i]]++;
    b[src[i + 1]]++;
  }
  if (i < src.length) {
    a[src[i]]++;
  }
  for (var s = 0; s < 256; s++) {
    a[s] += b[s];
  }
  return a;
}

/// Whether an entropy coder could store [src] in fewer than [budget]
/// bytes, judged on its first bytes: their collision entropy, which no
/// code beats, sets the bound.
bool entropyMayWin(Uint8List src, int budget) {
  final n = src.length < _sampleSize ? src.length : _sampleSize;
  final counts = byteCounts(Uint8List.sublistView(src, 0, n));
  // An unbiased estimate of the chance that two bytes are equal.
  var squares = 0;
  for (final c in counts) {
    squares += c * c;
  }
  final collision = (squares - n) / (n * (n - 1));
  if (collision <= 0) {
    return true;
  }
  final bits = -log(collision) / ln2;
  return src.length * bits / 8 < budget;
}

/// Huffman or FSE codes the differences between the bytes of [src], which
/// stay small in smooth channels of pixels or samples, as a plan of fewer
/// than [budget] bytes in at most [steppedNodes] nodes; or null if it would
/// take more or the first bytes do not promise it.
///
/// The differences need no ZigZag, which only renames the bytes: they are
/// as uneven without it, and decode in one pass less.
Plan? steppedPlan(Uint8List src, int budget) {
  final n = src.length, head = n < _sampleSize ? n : _sampleSize;
  final sample = byteDeltas(Uint8List.sublistView(src, 0, head));
  if (!entropyMayWin(sample, budget * head ~/ n)) {
    return null;
  }
  final deltas = byteDeltas(src);
  final plan = entropyPlan(deltas, byteCounts(deltas), budget)?.then([
    (TransformId.fromNum, const [0]),
    (TransformId.delta, src.sublist(0, 1)),
    (TransformId.toNum, const []),
  ]);
  return plan != null && plan.size < budget ? plan : null;
}

/// The most nodes [steppedPlan] takes: an entropy coder, its table and the
/// three that undo the differences.
const steppedNodes = 5;

/// Huffman or FSE codes [src], bytes with [counts], as a plan of fewer
/// than [budget] bytes, or null if it would take more or fewer than two
/// byte values occur.
///
/// Huffman spends a whole number of bits on each byte, FSE fractions of
/// one. FSE encodes slower, so it must save a thirty-second. The tables
/// and streams take the shapes Meta's encoder gives blocks it does not
/// split: bit-packed Huffman weights and one Huffman stream, or FSE counts
/// in Zstandard's form and two FSE states, four from 1000 bytes.
Plan? entropyPlan(Uint8List src, Uint32List counts, int budget) {
  var present = 0, last = 0;
  for (var s = 0; s < 256; s++) {
    if (counts[s] != 0) {
      present++;
      last = s;
    }
  }
  if (present < 2) {
    return null;
  }
  final lengths = huffmanLengths(counts, _maxBits);
  var bits = 0;
  for (var s = 0; s < 256; s++) {
    bits += counts[s] * lengths[s];
  }
  final weights = huffmanWeights(lengths);
  var largest = 0;
  for (final w in weights) {
    if (w > largest) {
      largest = w;
    }
  }
  final packed = packedBits(largest);
  // The codes, the packed weights, and about 24 bytes of graph and headers.
  final huffman = ((bits + 8) >>> 3) + packedSize(weights.length, packed) + 24;
  // A byte of FSE count c in a table of 2^tableLog takes log2(2^tableLog/c)
  // bits on average, and the states their table log each.
  final n = src.length, tableLog = fseTableLog(n, last);
  final norm = fseNormalize(counts, n, tableLog);
  final states = n < 1000 ? 2 : 4;
  var fseBits = states * tableLog + 8.0;
  for (var s = 0; s <= last; s++) {
    if (counts[s] != 0) {
      fseBits += counts[s] * (tableLog - log(norm[s]) / ln2);
    }
  }
  final table = writeFseCounts(norm, tableLog);
  final fse = (fseBits / 8).ceil() + table.length + 24;
  if ((fse < huffman - (huffman >>> 5) ? fse : huffman) >= budget) {
    return null;
  }
  final size = <int>[];
  for (var left = n; left > 0; left >>>= 8) {
    size.add(left & 255);
  }
  final Plan plan;
  if (fse < huffman - (huffman >>> 5)) {
    plan = Plan.join((
      TransformId.fse,
      [states, ...size]
    ), [
      Plan(table, [(TransformId.fseCounts, const [])]),
      Plan(encodeFse(src, norm, states)),
    ]);
  } else {
    plan = Plan.join((
      TransformId.huffman,
      [0, ...size]
    ), [
      Plan(pack(weights, packed), [
        (TransformId.packInts, packHeader(weights.length, packed, 1)),
      ]),
      Plan(encodeHuffman(src, weights, bits)),
    ]);
  }
  return plan.size < budget ? plan : null;
}
