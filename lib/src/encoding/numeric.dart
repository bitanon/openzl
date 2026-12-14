// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/delta.dart';
import '../core/format.dart';
import '../core/writer.dart';
import 'plan.dart';

/// Tries a constant stride or packed deltas for the integers in [src].
/// The first 32 deltas bound the smallest possible packed stream.
Plan? numericPlan(Uint8List src, int width, int budget) {
  final count = src.length ~/ width - 1;
  final bytes = ByteData.sublistView(src);
  final mask = wordMask(width);
  final sample = min(32, count);
  var prev = readWord(bytes, 0, width);
  var step = 0, union = 0, constant = true;
  for (var i = 1; i <= sample; i++) {
    final value = readWord(bytes, i * width, width);
    final delta = (value - prev) & mask;
    union |= zigzag(delta, mask);
    if (union > (mask >>> 1)) {
      return null;
    }
    if (i == 1) {
      step = delta;
    } else if (delta != step) {
      constant = false;
    }
    prev = value;
  }
  final packed = packedSize(count, packedBits(union));
  if (constant &&
      packed > width + 4 &&
      _continuesStride(src, width, sample + 1, prev, step)) {
    return _stridePlan(src, width, step, count);
  }
  return packed > budget ? null : deltaPlan(src, width, budget);
}

// Verify the stride beyond the sample, from integer [from] on, where
// [prev] is the integer before it.
bool _continuesStride(Uint8List src, int width, int from, int prev, int step) =>
    switch (width) {
      1 => _strideHolds(src, from, prev, step, 0xff),
      2 => _strideHolds(words16(src), from, prev, step, 0xffff),
      _ => _strideHolds(words32(src), from, prev, step, 0xffffffff),
    };

// Each caller passes one list class, so each inlined copy reads one typed
// list directly.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool _strideHolds(List<int> words, int from, int prev, int step, int mask) {
  for (var i = from; i < words.length; i++) {
    prev = (prev + step) & mask;
    if (words[i] != prev) {
      return false;
    }
  }
  return true;
}

/// Packs the ZigZag deltas of the integers of [width] bytes in [src].
///
/// Given a [budget], returns null unless each delta takes fewer bits than
/// an integer and all fit in [budget] bytes.
Plan? deltaPlan(Uint8List src, int width, [int? budget]) {
  final (values, union) = zigzagDeltas(src, width);
  final bits = packedBits(union);
  final count = values.length;
  if (budget != null && (bits >= width * 8 || bits * count > budget * 8)) {
    return null;
  }
  return Plan(pack(values, bits), [
    (TransformId.packInts, packHeader(count, bits, width)),
    (TransformId.zigzag, const []),
    (TransformId.delta, src.sublist(0, width)),
    (TransformId.toNum, const []),
  ]);
}

// A constant stride needs only the first value and a single delta.
Plan _stridePlan(Uint8List src, int width, int step, int count) {
  final stride = Uint8List(width);
  writeWord(ByteData.sublistView(stride), 0, width, step);
  return Plan(stride, [
    (TransformId.fromStruct, [width]),
    (TransformId.constantFixed, varint(count)),
    (TransformId.numToStruct, const []),
    (TransformId.delta, src.sublist(0, width)),
    (TransformId.toNum, const []),
  ]);
}
