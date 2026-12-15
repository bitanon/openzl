// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'delta.dart';

/// [distances], integers of [width] bytes: 1, 2 or 4, as a typed list.
List<int> sparseDistances(Uint8List distances, int width) => switch (width) {
      1 => distances,
      2 => words16(distances),
      _ => words32(distances),
    };

/// The number of elements sparse coding restores from [distances] and
/// [literals] elements.
int sparseCount(List<int> distances, int literals) {
  var count = literals;
  for (var i = 0; i < distances.length; i++) {
    count += distances[i];
  }
  return count;
}

/// Undoes sparse coding into [count] elements of [width] bytes: before
/// each element of [values], as many copies of [dominant] as the next of
/// [distances] says, and after the last, the copies of a final distance
/// if there is one. [dominant] holds the low bytes of the repeated value.
Uint8List unsparse(
  List<int> distances,
  Uint8List values,
  int width,
  Uint8List dominant,
  int count,
) {
  final out = Uint8List(count * width);
  final pattern = Uint8List(width)..setAll(0, dominant);
  final zero = !pattern.any((b) => b != 0);
  var p = 0;
  for (var i = 0; i < distances.length; i++) {
    final end = p + distances[i] * width;
    if (!zero) {
      _fill(out, p, end, pattern);
    }
    p = end;
    if (i * width < values.length) {
      out.setRange(p, p += width, values, i * width);
    }
  }
  return out;
}

// Repeats [pattern] from [start] to [end], doubling the copied run.
void _fill(Uint8List out, int start, int end, Uint8List pattern) {
  if (start == end) {
    return;
  }
  out.setAll(start, pattern);
  for (var run = pattern.length; start + run < end; run *= 2) {
    final to = start + 2 * run < end ? start + 2 * run : end;
    out.setRange(start + run, to, out, start);
  }
}
