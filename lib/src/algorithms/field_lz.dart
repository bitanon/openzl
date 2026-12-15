// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'constant.dart';

// See src/openzl/codecs/lz/decode_field_lz.c in meta/openzl.

/// Decodes Field LZ into at most [capacity] records of [width] bytes, a
/// power of two.
///
/// Each 16-bit token of [tokens] codes a sequence: literal records copied
/// from [literals], then a match that repeats earlier records. Bits 0-1
/// pick the offset: 3 reads one from [offsets], 0 to 2 reuse a recent one.
/// Bits 2-5 hold the literal count and bits 6-9 the match length less its
/// minimum; 15 adds the next value of [literalExtras] or [matchExtras].
/// Offsets and the streams of extras hold 32-bit integers. The literals
/// left after the last token end the output.
Uint8List decodeFieldLz(
  Uint8List literals,
  Uint8List tokens,
  Uint8List offsets,
  Uint8List literalExtras,
  Uint8List matchExtras,
  int width,
  int capacity,
) {
  final size = capacity * width;
  final out = Uint8List(size);
  if (tokens.isEmpty) {
    if (literals.length > size) {
      throw const FormatException('Invalid Field LZ size');
    }
    out.setAll(0, literals);
    return _trim(out, literals.length);
  }
  final shift = width.bitLength - 1;
  final minMatch = width == 1 ? 4 : (width == 2 ? 2 : 1);
  // Lengths and offsets are 32-bit in the C library: the masks wrap them
  // as it does.
  var rep0 = 1 << shift, rep1 = 2 << shift, rep2 = 4 << shift;
  var lit = 0, p = 0, off = 0, le = 0, me = 0;
  for (var t = 0; t < tokens.length; t += 2) {
    final token = tokens[t] | (tokens[t + 1] << 8);
    final code = token & 3;
    final int offset;
    if (code == 0) {
      offset = rep0;
    } else {
      if (code == 3) {
        offset = (_read32(offsets, off) << shift) & 0xffffffff;
        off += 4;
        rep2 = rep1;
      } else if (code == 1) {
        offset = rep1;
      } else {
        offset = rep2;
        rep2 = rep1;
      }
      rep1 = rep0;
      rep0 = offset;
    }
    var literal = (token >>> 2) & 15;
    if (literal == 15) {
      literal += _read32(literalExtras, le);
      le += 4;
    }
    literal = (literal << shift) & 0xffffffff;
    var match = ((token >>> 6) & 15) + minMatch;
    if (match == 15 + minMatch) {
      match += _read32(matchExtras, me);
      me += 4;
    }
    match = (match << shift) & 0xffffffff;
    if (literal + match > size - p) {
      throw const FormatException('Invalid Field LZ size');
    }
    if (literal > literals.length - lit) {
      throw const FormatException('Invalid Field LZ literals');
    }
    out.setRange(p, p + literal, literals, lit);
    lit += literal;
    p += literal;
    if (offset == 0 || offset > p) {
      throw const FormatException('Invalid Field LZ offset');
    }
    repeatBytes(out, p - offset, p, p + match);
    p += match;
  }
  final rest = literals.length - lit;
  if (rest > size - p) {
    throw const FormatException('Invalid Field LZ size');
  }
  out.setRange(p, p + rest, literals, lit);
  if (off != offsets.length ||
      le != literalExtras.length ||
      me != matchExtras.length) {
    throw const FormatException('Invalid Field LZ sequences');
  }
  return _trim(out, p + rest);
}

// Reads the little-endian 32-bit integer at [pos] of [data].
int _read32(Uint8List data, int pos) {
  if (pos == data.length) {
    throw const FormatException('Invalid Field LZ sequences');
  }
  return data[pos] |
      (data[pos + 1] << 8) |
      (data[pos + 2] << 16) |
      (data[pos + 3] << 24);
}

// The first [length] bytes of [out], copied if they fill less than half.
Uint8List _trim(Uint8List out, int length) => length * 2 < out.length
    ? out.sublist(0, length)
    : Uint8List.sublistView(out, 0, length);
