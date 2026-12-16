// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/delta.dart';
import '../algorithms/delta64.dart';
import '../core/format.dart';
import '../core/writer.dart';
import 'plan.dart';

/// Tries a constant stride or packed deltas for the integers of [width]
/// bytes, 1, 2, 4 or 8, in [src]. The first 32 deltas bound the smallest
/// possible packed stream.
Plan? numericPlan(Uint8List src, int width, int budget) {
  final count = src.length ~/ width - 1;
  final sample = min(32, count);
  if (width == 8) {
    final bits = deltaSpanBits64(src, sample);
    return bits > 32 || packedSize(count, bits) > budget
        ? null
        : _offsetPlan64(src, budget);
  }
  final bytes = ByteData.sublistView(src);
  final mask = wordMask(width);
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
  final zigzagBits = packedBits(union);
  var spanBits = zigzagBits;
  // Range packing saves at least a bit per delta to pay for its header of
  // up to width + 3 bytes, so short blocks skip it.
  if (count >= 8 * (width + 3)) {
    final (lo, hi) = deltaRange(src, width, sample);
    spanBits = packedBits(hi - lo);
  }
  final packed = packedSize(count, spanBits);
  if (constant &&
      packed > width + 4 &&
      _continuesStride(src, width, sample + 1, prev, step)) {
    return _stridePlan(src, width, _word(step, width), count);
  }
  // Range packing is weighed only where the sample's widths would pay for
  // its header.
  final offset =
      packedSize(count, spanBits) + width + 3 < packedSize(count, zigzagBits);
  return packed > budget
      ? null
      : deltaPlan(src, width, budget: budget, offset: offset);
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

/// Packs the deltas of the integers of [width] bytes, 1, 2 or 4, in [src]:
/// ZigZag-encoded, or with [offset], minus the smallest when that saves
/// more than the range packing header costs.
///
/// Given a [budget], returns null unless each delta takes fewer bits than
/// an integer and all fit in [budget] bytes.
Plan? deltaPlan(
  Uint8List src,
  int width, {
  int? budget,
  bool offset = false,
}) {
  final (values, union) = zigzagDeltas(src, width);
  final bits = packedBits(union);
  final count = values.length;
  var lo = 0, span = bits;
  if (offset) {
    final range = deltaRange(src, width, count);
    lo = range.$1;
    span = packedBits(range.$2 - lo);
  }
  final fewest = min(bits, span);
  if (budget != null && (fewest >= width * 8 || fewest * count > budget * 8)) {
    return null;
  }
  // The range packing node and its header take at most width + 3 bytes.
  if (packedSize(count, span) + width + 3 < packedSize(count, bits)) {
    return _packedPlan(
      offsetDeltas(src, width, lo),
      span,
      width,
      _word(lo, width),
      src.sublist(0, width),
    );
  }
  return Plan(pack(values, bits), [
    (TransformId.packInts, packHeader(count, bits, width)),
    (TransformId.zigzag, const []),
    (TransformId.delta, src.sublist(0, width)),
    (TransformId.toNum, const []),
  ]);
}

// Packs the deltas of the 64-bit integers in [src] minus the smallest, or
// stores a constant stride, within [budget] bytes.
Plan? _offsetPlan64(Uint8List src, int budget) {
  final deltas = offsetDeltas64(src);
  if (deltas == null) {
    return null;
  }
  final (:values, min: lo, :bits) = deltas;
  final count = src.length ~/ 8 - 1;
  if (bits == 0) {
    return _stridePlan(src, 8, lo, count);
  }
  return packedSize(count, bits) > budget
      ? null
      : _packedPlan(values, bits, 8, lo, src.sublist(0, 8));
}

// [values], deltas minus [lo], packed in [bits] bits each, then widened to
// integers of [width] bytes plus [lo], then summed from [first].
Plan _packedPlan(
  Uint32List values,
  int bits,
  int width,
  Uint8List lo,
  Uint8List first,
) {
  final packed = bits <= 8 ? 1 : (bits <= 16 ? 2 : 4);
  return Plan(pack(values, bits), [
    (TransformId.packInts, packHeader(values.length, bits, packed)),
    (TransformId.rangePack, [width, if (lo.any((b) => b != 0)) ...lo]),
    (TransformId.delta, first),
    (TransformId.toNum, const []),
  ]);
}

// A constant stride needs only the first value and a single delta.
Plan _stridePlan(Uint8List src, int width, Uint8List step, int count) =>
    Plan(step, [
      (TransformId.fromStruct, [width]),
      (TransformId.constantFixed, varint(count)),
      (TransformId.numToStruct, const []),
      (TransformId.delta, src.sublist(0, width)),
      (TransformId.toNum, const []),
    ]);

// The low [width] bytes, 1, 2 or 4, of [x], little-endian.
Uint8List _word(int x, int width) {
  final out = Uint8List(width);
  writeWord(ByteData.sublistView(out), 0, width, x);
  return out;
}
