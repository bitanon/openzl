// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/src/algorithms/bitpack.dart';
import 'package:openzl/src/algorithms/unpack.dart';
import 'package:test/test.dart';

import '../utils.dart';

void main() {
  test('byte scan includes every lane and partial final word', () {
    for (var length = 1; length <= 12; length++) {
      for (var value = 0; value <= 255; value++) {
        final bytes = Uint8List(length)..fillRange(0, length, value);
        final bits = max(1, value.bitLength);
        expect(scanBytes(bytes), (bits, true));
        if (length > 1 && value != 0) {
          for (var i = 0; i < length; i++) {
            final single = Uint8List(length)..[i] = value;
            expect(scanBytes(single), (bits, false));
          }
        }
      }
    }
  });

  // Meta OpenZL src/openzl/codecs/bitpack/spec.md. Place each bit at its
  // absolute position in the packed stream and in the little-endian word.
  test('packed streams agree with the specification at every bit width', () {
    final random = Random(491);
    for (final width in [1, 2, 4, 8]) {
      for (var bits = 1; bits <= width * 8; bits++) {
        for (var count = 1; count <= 17; count++) {
          final raw = Uint8List(count * width);
          final packed = Uint8List((bits * count / 8).ceil());
          for (var i = 0; i < count; i++) {
            for (var b = 0; b < bits; b++) {
              final bit = random.nextInt(2);
              final pos = bits * i + b;
              packed[pos ~/ 8] |= bit << (pos % 8);
              raw[width * i + b ~/ 8] |= bit << (b % 8);
            }
          }
          final extra = packed.length * 8 ~/ bits - count;
          final header = Uint8List.fromList([
            [1, 2, 4, 8].indexOf(width) * 64 + bits - 1,
            if (extra > 0) extra,
          ]);
          expect(unpack(packed, header, width, raw.length), raw);
          if (width <= 4) {
            final values = Uint32List(count);
            for (var i = 0; i < raw.length; i++) {
              values[i ~/ width] |= raw[i] << (8 * (i % width));
            }
            expect(packHeader(count, bits, width), header);
            expect(pack(width == 1 ? raw : values, bits), packed);
          }
        }
      }
    }
  });

  test('full-width unpack checks the limit and owns its bytes', () {
    final data = Uint8List.fromList([0, 128, 255]);
    final header = Uint8List.fromList([7]);
    expect(
      () => unpack(data, header, 1, 2),
      throwsWith<FormatException>(
        'FormatException: OpenZL output exceeds limit',
      ),
    );
    final decoded = unpack(data, header, 1, 3);
    data.fillRange(0, data.length, 0);
    expect(decoded, [0, 128, 255]);
  });
}
