// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../algorithms/delta.dart';
import '../algorithms/delta64.dart';
import '../algorithms/transpose.dart';
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/writer.dart';
import 'plan.dart';

/// Blocks below this size skip Zstandard, whose setup outweighs its gain.
const zstdMinimum = 256;

// Blocks below this size try Zstandard on the bytes only.
const _numericMinimum = 4096;

// The leading bytes of a larger block that rank the chains.
const _sampleSize = 16384;

/// Ways to reshape a block for Zstandard, and how many nodes undo each.
enum _Chain {
  bytes(1),
  transposed(4),
  deltas(5),
  transposedDeltas(7);

  const _Chain(this.nodes);

  final int nodes;
}

/// The smallest plan that ends in Zstandard for [src], if it is a
/// sixteenth smaller than [best] bytes: Zstandard decodes slower than the
/// plans it replaces. Plans take at most [maxNodes] nodes and compress at
/// Zstandard [level].
///
/// Integers of the width that [numericWidth] finds are also tried
/// transposed, as ZigZag deltas, or both. A block larger than the sample
/// is compressed in full with the chain that does best on its start.
Plan? zstdPlan(Uint8List src, int best, int maxNodes, int level) {
  final width = src.length >= _numericMinimum ? numericWidth(src) : 0;
  // Bytes that neither LZ4 nor bit packing shrank look random: Zstandard
  // would find nothing either.
  if (width == 0 && best >= src.length) {
    return null;
  }
  final chains = [
    for (final chain in _Chain.values)
      if (chain.nodes <= maxNodes && (width != 0 || chain == _Chain.bytes))
        chain,
  ];
  final target = best - best ~/ 16;
  final whole = src.length <= _sampleSize;
  final sample = whole ? src : Uint8List.sublistView(src, 0, _sampleSize);
  var top = _plan(sample, _Chain.bytes, width, level);
  var chain = _Chain.bytes;
  for (final next in chains.skip(1)) {
    final plan = _plan(sample, next, width, level);
    if (plan.size < top.size) {
      top = plan;
      chain = next;
    }
  }
  if (!whole) {
    // Only a chain whose sample promises the target runs on the whole block.
    if (top.size * src.length >= target * sample.length) {
      return null;
    }
    top = _plan(src, chain, width, level);
  }
  return top.size < target ? top : null;
}

/// The integer width, 2, 4 or 8, whose first 32 deltas need the smallest
/// share of their bits, at most three quarters, or 0 when none does.
int numericWidth(Uint8List src) {
  var width = 0;
  var share = 0.75;
  for (final w in const [8, 4, 2]) {
    if (src.length % w != 0) {
      continue;
    }
    final bits = w == 8 ? deltaSpanBits64(src, 32) : _spanBits(src, w);
    if (bits / (8 * w) <= share) {
      share = bits / (8 * w);
      width = w;
    }
  }
  return width;
}

int _spanBits(Uint8List src, int width) {
  final (lo, hi) = deltaRange(src, width, 32);
  return (hi - lo).bitLength;
}

// Compresses [src] at [level], reshaped by [chain] for integers of [width]
// bytes.
Plan _plan(Uint8List src, _Chain chain, int width, int level) {
  const zstd = (TransformId.zstd, <int>[]);
  switch (chain) {
    case _Chain.bytes:
      return Plan(compressZstd(src, level), const [zstd]);
    case _Chain.transposed:
      return Plan(compressZstd(transposeBytes(src, width), level), [
        zstd,
        (TransformId.fromStruct, varint(src.length ~/ width)),
        (TransformId.transpose, const []),
        (TransformId.toStruct, const []),
      ]);
    case _Chain.deltas:
      return Plan(compressZstd(_deltas(src, width), level), [
        zstd,
        (TransformId.fromNum, [width.bitLength - 1]),
        (TransformId.zigzag, const []),
        (TransformId.delta, src.sublist(0, width)),
        (TransformId.toNum, const []),
      ]);
    case _Chain.transposedDeltas:
      final deltas = transposeBytes(_deltas(src, width), width);
      return Plan(compressZstd(deltas, level), [
        zstd,
        (TransformId.fromStruct, varint(src.length ~/ width - 1)),
        (TransformId.transpose, const []),
        (TransformId.numToStruct, const []),
        (TransformId.zigzag, const []),
        (TransformId.delta, src.sublist(0, width)),
        (TransformId.toNum, const []),
      ]);
  }
}

// The ZigZag deltas of the integers of [width] bytes in [src], as bytes.
Uint8List _deltas(Uint8List src, int width) => width == 8
    ? zigzagDeltas64(src)
    : narrowWords(zigzagDeltas(src, width).$1, width);
