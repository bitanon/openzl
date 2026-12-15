// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Replaces each of the [indices], little-endian integers of [indexWidth]
/// bytes, with its element of the [alphabet], whose elements are [width]
/// bytes wide.
Uint8List untokenize(
  Uint8List alphabet,
  int width,
  Uint8List indices,
  int indexWidth,
) {
  final size = alphabet.length ~/ width, count = indices.length ~/ indexWidth;
  final out = Uint8List(count * width);
  for (var i = 0, p = 0; i < count; i++, p += indexWidth) {
    var index = 0, high = 0;
    for (var k = 0; k < indexWidth; k++) {
      // Indices of more than 32 bits are past any alphabet.
      if (k < 4) {
        index |= indices[p + k] << (8 * k);
      } else {
        high |= indices[p + k];
      }
    }
    if (index >= size || high != 0) {
      throw const FormatException('Invalid token index');
    }
    if (width == 1) {
      out[i] = alphabet[index];
    } else {
      out.setRange(i * width, (i + 1) * width, alphabet, index * width);
    }
  }
  return out;
}

/// The number of bytes [packed] holds as [unflatpack] reads it with an
/// alphabet of [size] bytes.
int flatpackCount(int size, Uint8List packed) {
  if (packed.isEmpty || size == 0) {
    return 0;
  }
  return _end(packed) ~/ _width(size);
}

/// Replaces indices of the [alphabet], packed low bits first in [packed]
/// with as few bits as it needs, with their bytes. A 1 bit follows the
/// last index.
Uint8List unflatpack(Uint8List alphabet, Uint8List packed) {
  final size = alphabet.length, count = flatpackCount(size, packed);
  if (packed.isEmpty || size == 0) {
    return Uint8List(0);
  }
  final bits = _width(size), end = _end(packed);
  if (packed.last == 0 || end != count * bits) {
    throw const FormatException('Invalid flatpack');
  }
  final out = Uint8List(count), mask = (1 << bits) - 1;
  var word = 0, have = 0, p = 0;
  for (var i = 0; i < count; i++) {
    if (have < bits) {
      word |= packed[p++] << have;
      have += 8;
    }
    final index = word & mask;
    if (index >= size) {
      throw const FormatException('Invalid flatpack');
    }
    out[i] = alphabet[index];
    word >>>= bits;
    have -= bits;
  }
  return out;
}

// The number of bits of an index into an alphabet of [size] bytes.
int _width(int size) => size <= 1 ? size : (size - 1).bitLength;

// The position of the 1 bit that ends [packed], or of its lowest bit if
// the last byte is zero.
int _end(Uint8List packed) =>
    8 * (packed.length - 1) + (packed.last | 1).bitLength - 1;
