// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/src/algorithms/repeats.dart';
import 'package:openzl/src/algorithms/repeats_web.dart' as web;
import 'package:test/test.dart';

void main() {
  // The definition, a byte at a time.
  int counted(Uint8List data, int from, int to, int lag) {
    var count = 0;
    for (var i = from; i < to; i++) {
      if (data[i] == data[i - lag]) {
        count++;
      }
    }
    return count;
  }

  test('repeated bytes, a word at a time, match the definition', () {
    final random = Random(65);
    // From all bytes equal to nearly none, with bytes on both sides of 128,
    // whose carries must stay within a byte.
    for (final values in const [
      [0],
      [0, 1],
      [127, 128, 255],
      [0, 1, 127, 128, 129, 254, 255],
    ]) {
      final data = Uint8List.fromList([
        for (var i = 0; i < 520; i++) values[random.nextInt(values.length)]
      ]);
      for (final offset in [0, 3]) {
        final view = Uint8List.sublistView(data, offset);
        final bytes = ByteData.sublistView(data, offset);
        for (var lag = 1; lag <= 64; lag++) {
          for (final to in [64, 72, 512]) {
            final expected = counted(view, 64, to, lag);
            expect(repeats(bytes, 64, to, lag), expected);
            expect(web.repeats(bytes, 64, to, lag), expected);
          }
        }
      }
    }
  });

  test('the longest range each takes', () {
    final data = ByteData(2048);
    expect(repeats(data, 8, 1024, 8), 1016);
    expect(web.repeats(data, 4, 1024, 4), 1020);
  });
}
