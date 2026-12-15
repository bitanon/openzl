// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/reader.dart';

/// The partitions of a partition header: contiguous ranges of unsigned
/// integers, each its base and the number of offset bits it reads, for
/// integers of [width] bytes. 64-bit values are held as two 32-bit halves,
/// which stay exact on JS.
final class Partitions {
  Partitions._(this.width, this.count);

  /// The element width: 1, 2, 4 or 8 bytes.
  final int width;

  /// The number of partitions, 1 to 256.
  final int count;

  /// The low and high 32 bits of each partition's first value.
  final baseLo = Uint32List(256), baseHi = Uint32List(256);

  /// The number of offset bits each partition reads, 0 to 64.
  final bits = Uint8List(256);
}

/// Reads the partitions of a partition [header], as the C library does.
///
/// The first byte holds log2 of the width in bits 0 and 1. With bit 2, the
/// rest of it names a preset and nothing else is read. Otherwise the first
/// value follows as a varint unless bit 3 says it is zero; then, with bit
/// 5, log2 of each size in `(flags >> 6) + 3` bits before a final 1 bit,
/// or else the sizes as varints. Throws [FormatException] for an unknown
/// preset, or sizes that are empty, more than 256, zero, past 2^64 or
/// one partition from zero.
Partitions readPartitions(Uint8List header) {
  if (header.isEmpty) {
    throw const FormatException('Invalid partition header');
  }
  final flags = header[0];
  final lo = <int>[], hi = <int>[];
  var startLo = 0, startHi = 0;
  if (flags & 4 != 0) {
    // Powers of two from 1 for offsets, 16 single values then powers of two
    // from 16 for lengths, or 2 then powers of two from 2 for 16 bits.
    final preset = flags >> 3;
    if (preset > 2) {
      throw const FormatException('Invalid partition header');
    }
    startLo = preset == 0 ? 1 : 0;
    if (preset == 1) {
      lo.addAll(List.filled(16, 1));
    }
    if (preset == 2) {
      lo.add(2);
    }
    for (var s = preset == 1 ? 16 : (preset == 2 ? 2 : 1);
        s <= (preset == 2 ? 0x8000 : 0x80000000);
        s *= 2) {
      lo.add(s);
    }
    hi.addAll(List.filled(lo.length, 0));
  } else {
    final r = ByteReader(header)..pos = 1;
    if (flags & 8 == 0) {
      (startLo, startHi) = r.varint64();
    }
    if (flags & 0x20 != 0) {
      _readPowers(header, r.pos, (flags >> 6) + 3, lo, hi);
    } else {
      while (r.pos < header.length) {
        if (lo.length == 256) {
          throw const FormatException('Invalid partition header');
        }
        final (l, h) = r.varint64();
        lo.add(l);
        hi.add(h);
      }
    }
  }
  final count = lo.length;
  if (count == 0 || count == 1 && startLo == 0 && startHi == 0) {
    throw const FormatException('Invalid partition header');
  }
  final parts = Partitions._(1 << (flags & 3), count);
  // Each base is the sum of the sizes before it; only the last may reach
  // 2^64 exactly.
  var sumLo = startLo, sumHi = startHi;
  for (var i = 0; i < count; i++) {
    parts.baseLo[i] = sumLo;
    parts.baseHi[i] = sumHi;
    final sizeLo = lo[i], sizeHi = hi[i];
    if (sizeLo == 0 && sizeHi == 0) {
      throw const FormatException('Invalid partition header');
    }
    // Offsets of ceil(log2(size)) bits: the bit length of size - 1.
    parts.bits[i] = sizeLo == 0
        ? 32 + (sizeHi - 1).bitLength
        : (sizeHi != 0 ? 32 + sizeHi.bitLength : (sizeLo - 1).bitLength);
    var l = sumLo + sizeLo, h = sumHi + sizeHi;
    if (l > 0xffffffff) {
      l -= 0x100000000;
      h++;
    }
    if (h > 0xffffffff) {
      if (i + 1 < count || l != 0 || h != 0x100000000) {
        throw const FormatException('Invalid partition header');
      }
      h = 0;
    }
    sumLo = l;
    sumHi = h;
  }
  return parts;
}

// Reads log2 of each size from the [bits]-bit fields of [header] from
// byte [pos], before a final 1 bit.
void _readPowers(
  Uint8List header,
  int pos,
  int bits,
  List<int> lo,
  List<int> hi,
) {
  if (pos == header.length || header.last == 0) {
    throw const FormatException('Invalid partition header');
  }
  final total = 8 * (header.length - pos) - 9 + header.last.bitLength;
  final count = total ~/ bits;
  if (total % bits != 0 || count > 256) {
    throw const FormatException('Invalid partition header');
  }
  var acc = 0, have = 0, j = pos;
  for (var i = 0; i < count; i++) {
    if (have < bits) {
      acc |= header[j++] << have;
      have += 8;
    }
    final log = acc & (1 << bits) - 1;
    acc >>= bits;
    have -= bits;
    lo.add(log < 32 ? 1 << log : 0);
    hi.add(log < 32 ? 0 : 1 << (log - 32));
  }
}

/// Undoes partitioning: each of [buckets] names a partition, whose base
/// plus as many bits of [offsets] as the partition reads is the next
/// integer. Unused bits at the end are ignored, as the C library does.
/// Throws [FormatException] for an unknown partition or too few bits.
Uint8List unpartition(Uint8List buckets, Uint8List offsets, Partitions p) {
  final width = p.width, count = p.count, limit = offsets.length * 8;
  final out = Uint8List(buckets.length * width);
  final bits = p.bits, baseLo = p.baseLo, baseHi = p.baseHi;
  var pos = 0;
  for (var i = 0, o = 0; i < buckets.length; i++, o += width) {
    final b = buckets[i];
    if (b >= count) {
      throw const FormatException('Invalid partition');
    }
    final n = bits[b];
    if (n > limit - pos) {
      throw const FormatException('Invalid partition offsets');
    }
    var lo = baseLo[b], carry = 0;
    if (n != 0) {
      lo += _read(offsets, pos, n < 32 ? n : 32);
      if (lo > 0xffffffff) {
        lo -= 0x100000000;
        carry = 1;
      }
    }
    if (width < 8) {
      out[o] = lo;
      if (width > 1) {
        out[o + 1] = lo >>> 8;
        if (width > 2) {
          out[o + 2] = lo >>> 16;
          out[o + 3] = lo >>> 24;
        }
      }
    } else {
      var hi = baseHi[b] + carry;
      if (n > 32) {
        hi += _read(offsets, pos + 32, n - 32);
      }
      hi &= 0xffffffff;
      for (var k = 0; k < 4; k++) {
        out[o + k] = lo >>> 8 * k;
        out[o + 4 + k] = hi >>> 8 * k;
      }
    }
    pos += n;
  }
  return out;
}

// The [count] bits, 1 to 32, at bit [pos] of [data], least significant
// bit first.
int _read(Uint8List data, int pos, int count) {
  var value = 0;
  for (var got = 0; got < count;) {
    final at = pos + got, shift = at & 7;
    final take = 8 - shift < count - got ? 8 - shift : count - got;
    value |= (data[at >> 3] >> shift & (1 << take) - 1) << got;
    got += take;
  }
  return value;
}
