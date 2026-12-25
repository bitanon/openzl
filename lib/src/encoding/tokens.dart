// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import '../algorithms/tokenize.dart';
import '../core/format.dart';
import '../core/limits.dart';
import 'plan.dart';

/// Blocks below this size are not tokenized.
const tokenizeMinimum = 4096;

/// Plans a stream within the given number of nodes: as a [column] of a
/// block whose graph is paid for, or as integers.
typedef StreamPlanner = Plan Function(
    Uint8List data, int maxNodes, bool column);

// The leading bytes whose values judge each width, and those that judge it
// again if they hold too many.
const _sampleSize = 8192, _longSample = 65536;

// The nodes of the alphabet's plan; the indices take the rest but four:
// the tokenize, its conversion to bytes and the two conversions to
// integers.
const _alphabetNodes = 8;

/// The fewest nodes a tokenized stream takes room in: the alphabet's, the
/// four conversions and five for the indices, as their numeric plans take.
const tokenNodes = _alphabetNodes + 4 + 5;

/// Tokenizes the integers of [src]: their distinct values, sorted, and the
/// index of each among them, each stream as [plans] plans it, if that
/// takes fewer than [budget] bytes in at most [maxNodes] nodes.
///
/// The width, 4, 2 or 8 bytes, is judged on the first 8 KiB, if a quarter
/// or fewer of its integers are distinct: the bytes their distinct values
/// and the entropy of the indices promise. The entropy of a sample is
/// biased low, the more so the wider the integers, so another width than
/// 4 must promise a sixteenth less.
///
/// So few integers cannot repeat thousands of values often. If enough of
/// them repeat still, the first 64 KiB judge the width, unless [src] is
/// [text], whose words Zstandard compresses better.
Plan? tokenPlan(
  Uint8List src,
  int budget,
  int maxNodes,
  StreamPlanner plans, {
  bool text = false,
}) {
  final n = src.length;
  final sample =
      n < _sampleSize ? src : Uint8List.sublistView(src, 0, _sampleSize);
  var width = 0;
  var estimate = budget.toDouble();
  for (final w in const [4, 2, 8]) {
    if (n % w != 0) {
      continue;
    }
    final found = tokenBits(sample, w) ??
        (!text && _mayRepeat(sample, w, n, budget)
            ? tokenBits(Uint8List.sublistView(src, 0, min(n, _longSample)), w)
            : null);
    if (found == null) {
      continue;
    }
    final size = n ~/ w * found.bits / 8 + found.values * w;
    if (size < (width == 0 ? estimate : estimate - estimate / 16)) {
      estimate = size;
      width = w;
    }
  }
  if (width == 0) {
    return null;
  }
  final tokens = tokenizeInts(src, width, min(n ~/ width >>> 2, 65536));
  if (tokens == null) {
    return null;
  }
  final (:alphabet, :indices, :indexWidth) = tokens;
  final plan = Plan.join((
    TransformId.tokenizeNumeric,
    const []
  ), [
    plans(alphabet, _alphabetNodes, false).then([
      (TransformId.fromNum, [width.bitLength - 1]),
    ]),
    plans(indices, maxNodes - _alphabetNodes - 4, indexWidth == 1).then([
      (TransformId.fromNum, [indexWidth - 1]),
    ]),
  ], const [
    (TransformId.toNum, []),
  ]);
  return plan.size < budget && plan.work(n) <= WorkBudget.limit(n)
      ? plan
      : null;
}

// Whether the integers of [width] bytes in [sample], more than a quarter of
// them distinct, may still take fewer than [budget] bytes as tokens in a
// block of [length]: three sixteenths repeat, as about 4,000 values in
// random order do, and the indices of as many values as a quarter fit.
bool _mayRepeat(Uint8List sample, int width, int length, int budget) {
  final count = sample.length ~/ width;
  return sample.length < length &&
      length ~/ width * (count >>> 2).bitLength < budget * 8 &&
      valueBits(sample, width, count * 13 >>> 4) != null;
}
