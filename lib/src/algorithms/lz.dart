// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'constant.dart';
import 'delta.dart';

/// [data], integers of [width] bytes, as a typed list. Integers of 8 bytes
/// must fit in 32 bits: no longer length or offset can be valid.
List<int> lzValues(Uint8List data, int width) {
  switch (width) {
    case 1:
      return data;
    case 2:
      return words16(data);
    case 4:
      return words32(data);
  }
  final words = words32(data);
  final values = Uint32List(words.length >>> 1);
  for (var i = 0; i < values.length; i++) {
    if (words[2 * i + 1] != 0) {
      throw const FormatException('Invalid LZ sequences');
    }
    values[i] = words[2 * i];
  }
  return values;
}

/// Decodes LZ sequences into exactly [size] bytes. Each sequence copies
/// the next of [literalLengths] bytes of [literals], then the next of
/// [matchLengths] bytes from the next of [offsets] bytes back, which must
/// be in the output. The literals left over come last.
Uint8List decodeLz(
  Uint8List literals,
  List<int> offsets,
  List<int> literalLengths,
  List<int> matchLengths,
  int size,
) {
  final out = Uint8List(size);
  var p = 0, l = 0;
  for (var i = 0; i < offsets.length; i++) {
    final length = literalLengths[i];
    if (length > literals.length - l || length > size - p) {
      throw const FormatException('Invalid LZ literals');
    }
    // Short copies are faster byte by byte than through setRange.
    if (length < 16) {
      for (var k = 0; k < length; k++) {
        out[p + k] = literals[l + k];
      }
    } else {
      out.setRange(p, p + length, literals, l);
    }
    p += length;
    l += length;
    final offset = offsets[i], match = matchLengths[i];
    if (offset == 0 || offset > p || match > size - p) {
      throw const FormatException('Invalid LZ match');
    }
    if (match < 16) {
      // Byte by byte, a match may overlap its own output.
      for (var k = p - offset, end = p + match; p < end; p++, k++) {
        out[p] = out[k];
      }
    } else {
      repeatBytes(out, p - offset, p, p + match);
      p += match;
    }
  }
  if (literals.length - l != size - p) {
    throw const FormatException('Invalid LZ literals');
  }
  out.setRange(p, size, literals, l);
  return out;
}

/// Splits [muxed] bytes into literal and match lengths, integers of [width]
/// bytes. The low [split] bits of each byte are a literal length and the
/// rest, plus [bias], a match length. A length at its largest value adds
/// the next of [long] integers, the literal length first, and wraps at
/// [width] bytes. Every long integer must be used.
(Uint8List, Uint8List) unmuxLengths(
  Uint8List muxed,
  Uint8List long,
  int width,
  int split,
  int bias,
) {
  final n = muxed.length;
  final mask = (1 << split) - 1, top = bias + (1 << (8 - split)) - 1;
  final literals = Uint8List(n * width), matches = Uint8List(n * width);
  var k = 0;
  if (width == 8) {
    // Each integer as its low and high 32 bits.
    final extra = words32(long);
    final ll = Uint32List.view(literals.buffer);
    final ml = Uint32List.view(matches.buffer);
    for (var i = 0; i < n; i++) {
      final byte = muxed[i];
      var lo = byte & mask, hi = 0;
      if (lo == mask) {
        if (k == extra.length) {
          throw const FormatException('Invalid muxed lengths');
        }
        lo += extra[k];
        hi = (extra[k + 1] + (lo > 0xffffffff ? 1 : 0)) & 0xffffffff;
        lo &= 0xffffffff;
        k += 2;
      }
      ll[2 * i] = lo;
      ll[2 * i + 1] = hi;
      lo = bias + (byte >>> split);
      hi = 0;
      if (lo == top) {
        if (k == extra.length) {
          throw const FormatException('Invalid muxed lengths');
        }
        lo += extra[k];
        hi = (extra[k + 1] + (lo > 0xffffffff ? 1 : 0)) & 0xffffffff;
        lo &= 0xffffffff;
        k += 2;
      }
      ml[2 * i] = lo;
      ml[2 * i + 1] = hi;
    }
    if (k != extra.length) {
      throw const FormatException('Invalid muxed lengths');
    }
    return (literals, matches);
  }
  final extra = switch (width) {
    1 => long,
    2 => words16(long),
    _ => words32(long),
  };
  // Typed views wrap each length at the width.
  final List<int> ll, ml;
  switch (width) {
    case 1:
      ll = literals;
      ml = matches;
    case 2:
      ll = Uint16List.view(literals.buffer);
      ml = Uint16List.view(matches.buffer);
    default:
      ll = Uint32List.view(literals.buffer);
      ml = Uint32List.view(matches.buffer);
  }
  for (var i = 0; i < n; i++) {
    final byte = muxed[i];
    var length = byte & mask;
    if (length == mask) {
      if (k == extra.length) {
        throw const FormatException('Invalid muxed lengths');
      }
      length += extra[k++];
    }
    ll[i] = length;
    length = bias + (byte >>> split);
    if (length == top) {
      if (k == extra.length) {
        throw const FormatException('Invalid muxed lengths');
      }
      length += extra[k++];
    }
    ml[i] = length;
  }
  if (k != extra.length) {
    throw const FormatException('Invalid muxed lengths');
  }
  return (literals, matches);
}
