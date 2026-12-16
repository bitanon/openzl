// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The web's 64-bit deltas on 32-bit halves against the VM's in one int.
@TestOn('vm')
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/src/algorithms/delta64.dart' as vm;
import 'package:openzl/src/algorithms/delta64_web.dart' as web;
import 'package:test/test.dart';

void main() {
  // Integers from [values] at byte [offset] of a larger buffer.
  Uint8List bytes(List<int> values, int offset) {
    final out = Uint8List(offset + 8 * values.length);
    final view = ByteData.sublistView(out);
    for (var i = 0; i < values.length; i++) {
      view.setInt64(offset + 8 * i, values[i], Endian.little);
    }
    return Uint8List.sublistView(out, offset);
  }

  void same(List<int> values, {int? bits}) {
    for (final offset in [0, 3]) {
      final input = bytes(values, offset);
      final count = values.length - 1;
      final span = vm.deltaSpanBits64(input, count);
      expect(web.deltaSpanBits64(input, count), span, reason: '$values');
      if (bits != null) {
        expect(span, bits, reason: '$values');
      }
      expect(web.zigzagDeltas64(input), vm.zigzagDeltas64(input));
      final a = vm.offsetDeltas64(input), b = web.offsetDeltas64(input);
      expect(a == null, span > 32);
      if (a != null && b != null) {
        expect(b.values, a.values);
        expect(b.min, a.min);
        expect(b.bits, a.bits);
      } else {
        expect(b, isNull);
      }
    }
  }

  test('spans around 2^32 and 2^63, and constant steps', () {
    const big = -1 >>> 1; // 2^63 - 1
    same([0, 5, 10, 15], bits: 0);
    same([10, 7, 4, 1], bits: 0);
    same([0, 1, 0xffffffff + 1], bits: 32);
    same([0, 0, 0xffffffff + 1], bits: 33);
    same([0, -0x80000000, 0x80000000], bits: 33);
    same([-5, 0x7fffffff, -0x80000000, 3], bits: 33);
    same([big, -big - 1, big], bits: 2); // Deltas of 1 and -1, wrapped.
    same([0, big, 0, -big - 1], bits: 64);
    same([1 << 40, (1 << 40) + 3, (1 << 40) - 2, 1 << 41]);
  });

  test('random walks of every step size', () {
    final random = Random(64);
    for (var bits = 1; bits <= 63; bits++) {
      var x = random.nextInt(1 << 32) << 31;
      final values = [
        for (var i = 0; i < 40; i++)
          x += (random.nextInt(1 << 30) << (bits > 30 ? bits - 30 : 0)) -
              (1 << (bits - 1)),
      ];
      same(values);
    }
  });
}
