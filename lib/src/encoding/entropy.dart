// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show ln2, log;
import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/huffman.dart';
import '../core/format.dart';
import 'plan.dart';

/// Blocks below this size skip Huffman: its table and headers outweigh
/// what it saves.
const huffmanMinimum = 4096;

/// Columns of a split block, whose graph the block already pays for, use
/// Huffman from this size.
const columnHuffmanMinimum = 1024;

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

/// Whether Huffman could store [src] in fewer than [budget] bytes, judged
/// on its first bytes: their collision entropy, which no code beats, sets
/// the bound.
bool huffmanMayWin(Uint8List src, int budget) {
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

/// Huffman codes [src], bytes with [counts], as a plan of fewer than
/// [budget] bytes, or null if it would take more or fewer than two byte
/// values occur.
///
/// The weights are bit packed, and the codes stored in one stream, as
/// Meta's encoder writes them for blocks it does not split.
Plan? huffmanPlan(Uint8List src, Uint32List counts, int budget) {
  var present = 0;
  for (final c in counts) {
    if (c != 0) {
      present++;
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
  final estimate = ((bits + 8) >>> 3) + packedSize(weights.length, packed) + 24;
  if (estimate >= budget) {
    return null;
  }
  final n = src.length;
  final header = [0];
  for (var size = n; size > 0; size >>>= 8) {
    header.add(size & 255);
  }
  final plan = Plan.join((
    TransformId.huffman,
    header
  ), [
    Plan(pack(weights, packed), [
      (TransformId.packInts, packHeader(weights.length, packed, 1)),
    ]),
    Plan(encodeHuffman(src, weights, bits)),
  ]);
  return plan.size < budget ? plan : null;
}
