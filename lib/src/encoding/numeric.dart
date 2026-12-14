// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/delta.dart';
import '../core/format.dart';
import '../core/writer.dart';
import 'plan.dart';

/// Stores the integers of [width] bytes in [src] as a constant stride or as
/// packed deltas, in at most [budget] bytes, or returns null.
Plan? numericPlan(Uint8List src, int width, int budget) {
  final step = _sampleStep(src, width, budget);
  if (step == null) {
    return null;
  }
  return _stridePlan(src, width, step) ?? deltaPlan(src, width, budget);
}

/// Packs the ZigZag deltas of the integers of [width] bytes in [src].
///
/// Given a [budget], returns null unless each delta takes fewer bits than
/// an integer and all fit in [budget] bytes.
Plan? deltaPlan(Uint8List src, int width, [int? budget]) {
  final (values, union) = zigzagDeltas(src, width);
  final bits = union == 0 ? 1 : union.bitLength;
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

// Rejects high-entropy candidates before computing every delta. Returns
// the first delta, or null when the first 32 deltas are too large, or vary
// while only a constant stride would fit in [budget] bytes.
int? _sampleStep(Uint8List src, int width, int budget) {
  final count = src.length ~/ width - 1;
  final bytes = ByteData.sublistView(src);
  final mask = 0xffffffff >>> (32 - width * 8);
  final sign = 1 << (width * 8 - 1);
  final sample = count < 32 ? count : 32;
  var prev = readWord(bytes, 0, width);
  var step = 0;
  for (var i = 1; i <= sample; i++) {
    final value = readWord(bytes, i * width, width);
    final d = (value - prev) & mask;
    if (d >= (sign >>> 1) && d < sign + (sign >>> 1)) {
      return null;
    }
    if (i == 1) {
      step = d;
    }
    if (step != d && count > budget * 8) {
      return null;
    }
    prev = value;
  }
  return step;
}

// A constant stride needs only the first value and a single delta. Returns
// null unless every integer of [src] is [step] more than the one before,
// and packing the deltas instead would take more than width + 4 bytes.
Plan? _stridePlan(Uint8List src, int width, int step) {
  final count = src.length ~/ width - 1;
  final bytes = ByteData.sublistView(src);
  final mask = 0xffffffff >>> (32 - width * 8);
  final sign = 1 << (width * 8 - 1);
  final first = readWord(bytes, 0, width);
  for (var i = 1; i <= count; i++) {
    if (readWord(bytes, i * width, width) != (first + step * i) & mask) {
      return null;
    }
  }
  // Packing the deltas takes at least one bit each, even a zero stride's.
  final zigzag = (step & sign) == 0 ? step * 2 : (mask - step) * 2 + 1;
  final bits = zigzag == 0 ? 1 : zigzag.bitLength;
  if (count * bits <= 8 * (width + 4)) {
    return null;
  }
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
