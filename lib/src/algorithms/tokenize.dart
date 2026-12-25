// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show ln2, log, min;
import 'dart:typed_data';

import 'delta.dart';

/// The integers of [width] bytes, 2, 4 or 8, in [src] as sorted tokenize
/// gives them: the distinct values in increasing order as unsigned
/// numbers, and the index of each integer among them in integers of
/// `indexWidth` bytes, 1 up to 256 values, 2 otherwise.
///
/// Null if more than [limit] distinct values occur, at most 65536, or if
/// they fill nine tenths of the range from the smallest to the largest:
/// subtracting the smallest stores those as well.
({Uint8List alphabet, Uint8List indices, int indexWidth})? tokenizeInts(
  Uint8List src,
  int width,
  int limit,
) {
  final count = src.length ~/ width;
  final found = _Tokens.of(_words(src, width), count, width == 8, limit);
  if (found == null) {
    return null;
  }
  final k = found.size, lo = found.lo, hi = found.hi;
  final order = found.sorted();
  final first = order.first, last = order.last;
  final range = (hi[last] - hi[first]) * 4294967296.0 + lo[last] - lo[first];
  if (k * 10 > (range + 1) * 9) {
    return null;
  }
  final alphabet = Uint8List(k * width);
  if (width == 2) {
    final values = Uint16List.view(alphabet.buffer);
    for (var r = 0; r < k; r++) {
      values[r] = lo[order[r]];
    }
  } else if (width == 4) {
    final values = Uint32List.view(alphabet.buffer);
    for (var r = 0; r < k; r++) {
      values[r] = lo[order[r]];
    }
  } else {
    final values = Uint32List.view(alphabet.buffer);
    for (var r = 0; r < k; r++) {
      values[2 * r] = lo[order[r]];
      values[2 * r + 1] = hi[order[r]];
    }
  }
  final rank = Uint32List(k);
  for (var r = 0; r < k; r++) {
    rank[order[r]] = r;
  }
  final ids = found.ids;
  if (k <= 256) {
    final indices = Uint8List(count);
    for (var i = 0; i < count; i++) {
      indices[i] = rank[ids[i]];
    }
    return (alphabet: alphabet, indices: indices, indexWidth: 1);
  }
  final indices = Uint16List(count);
  for (var i = 0; i < count; i++) {
    indices[i] = rank[ids[i]];
  }
  return (
    alphabet: alphabet,
    indices: indices.buffer.asUint8List(),
    indexWidth: 2,
  );
}

/// The distinct integers of [width] bytes, 2, 4 or 8, in [src], and the
/// bits each index takes when [tokenizeInts] tokenizes them, judged by the
/// entropy of the indices or of their differences, whichever is smaller: a
/// walk through the values takes small steps through the sorted indices.
/// Null if more than a quarter of the integers are distinct.
({int values, double bits})? tokenBits(Uint8List src, int width) {
  final count = src.length ~/ width;
  final found = _Tokens.of(_words(src, width), count, width == 8, count >>> 2);
  if (found == null) {
    return null;
  }
  final k = found.size, ids = found.ids, order = found.sorted();
  final rank = Uint32List(k);
  for (var r = 0; r < k; r++) {
    rank[order[r]] = r;
  }
  // Each step is above -k and below k.
  final counts = Uint32List(k), steps = Uint32List(2 * k);
  for (var i = 0, last = 0; i < count; i++) {
    final r = rank[ids[i]];
    counts[r]++;
    steps[r - last + k]++;
    last = r;
  }
  return (
    values: k,
    bits: min(_entropy(counts, count), _entropy(steps, count)),
  );
}

/// The entropy in bits of the integers of [width] bytes, 2, 4 or 8, in
/// [src], or null if more than [limit] of them are distinct.
double? valueBits(Uint8List src, int width, int limit) {
  final count = src.length ~/ width;
  final found = _Tokens.of(_words(src, width), count, width == 8, limit);
  if (found == null) {
    return null;
  }
  final counts = Uint32List(found.size);
  for (final id in found.ids) {
    counts[id]++;
  }
  return _entropy(counts, count);
}

// The entropy in bits of a value that takes each value with the given
// [counts] of [total].
double _entropy(Uint32List counts, int total) {
  var sum = 0.0;
  for (final c in counts) {
    if (c != 0) {
      sum += c * log(c);
    }
  }
  return (log(total) - sum / total) / ln2;
}

// The integers of [width] bytes in [src] as 32-bit words, two for each of
// 8 bytes: one list class for the hash loop.
Uint32List _words(Uint8List src, int width) =>
    width == 2 ? Uint32List.fromList(words16(src)) : words32(src);

// The distinct integers of a list in the order they first occur, and the
// id of each integer: the position of its value in that order.
final class _Tokens {
  _Tokens(this.size, this.pairs, this.lo, this.hi, this.ids);

  final int size;

  // Whether the values take 64 bits.
  final bool pairs;

  // The low and high 32 bits of each value, by id.
  final Uint32List lo, hi;

  // The id of each integer.
  final Uint32List ids;

  // The ids of the values in increasing order, as unsigned numbers.
  List<int> sorted() {
    final order = List<int>.generate(size, (i) => i);
    if (pairs) {
      order.sort((a, b) {
        final c = hi[a].compareTo(hi[b]);
        return c != 0 ? c : lo[a].compareTo(lo[b]);
      });
    } else {
      order.sort((a, b) => lo[a].compareTo(lo[b]));
    }
    return order;
  }

  // Hashes the [count] integers of [words], or of pairs of them, low word
  // first, into a table kept at most half full. Null past [limit] values.
  // Random reads of the table bound its time: removing the bounds checks
  // gained 3%.
  static _Tokens? of(Uint32List words, int count, bool pairs, int limit) {
    final lo = Uint32List(limit), hi = Uint32List(limit);
    final ids = Uint32List(count);
    var bits = 10;
    var table = Uint32List(1 << bits);
    var k = 0;
    for (var i = 0; i < count; i++) {
      final v = words[pairs ? 2 * i : i], u = pairs ? words[2 * i + 1] : 0;
      final mask = table.length - 1;
      var h = _hash(v, u) >>> (32 - bits);
      while (true) {
        final e = table[h];
        if (e == 0) {
          if (k == limit) {
            return null;
          }
          lo[k] = v;
          hi[k] = u;
          ids[i] = k++;
          table[h] = k;
          if (2 * k > table.length) {
            bits += 2;
            table = _rehash(lo, hi, k, bits);
          }
          break;
        }
        if (lo[e - 1] == v && (!pairs || hi[e - 1] == u)) {
          ids[i] = e - 1;
          break;
        }
        h = (h + 1) & mask;
      }
    }
    return _Tokens(k, pairs, lo, hi, ids);
  }

  // A table of 2^[bits] entries holding the first [k] values.
  static Uint32List _rehash(Uint32List lo, Uint32List hi, int k, int bits) {
    final table = Uint32List(1 << bits), mask = table.length - 1;
    for (var id = 0; id < k; id++) {
      var h = _hash(lo[id], hi[id]) >>> (32 - bits);
      while (table[h] != 0) {
        h = (h + 1) & mask;
      }
      table[h] = id + 1;
    }
    return table;
  }

  // 32 well-mixed bits of the value whose low and high words are [v] and
  // [u]. On dart2js the products are rounded, which changes only the
  // positions in the table.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  static int _hash(int v, int u) =>
      ((v ^ (u * 0x85ebca6b)) * 0x9e3779b1) & 0xffffffff;
}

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
  if (indexWidth <= 2) {
    // The widths numeric streams take, read through typed lists.
    switch (width) {
      case 1:
        final out = Uint8List(count);
        _gather(alphabet, size, indices, indexWidth, out, 1);
        return out;
      case 2:
        final out = Uint16List(count);
        _gather(words16(alphabet), size, indices, indexWidth, out, 1);
        return out.buffer.asUint8List();
      case 4:
        final out = Uint32List(count);
        _gather(words32(alphabet), size, indices, indexWidth, out, 1);
        return out.buffer.asUint8List();
      case 8:
        final out = Uint32List(2 * count);
        _gather(words32(alphabet), size, indices, indexWidth, out, 2);
        return out.buffer.asUint8List();
    }
  }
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
      _invalidIndex();
    }
    out.setRange(i * width, (i + 1) * width, alphabet, index * width);
  }
  return out;
}

// Copies the entry of [table] at each of the indices, of 1 or 2 bytes,
// into [out], in [words] words each.
//
// Bounds proof: with count = indices.length ~/ indexWidth, the bytes of
// index i end before i * indexWidth + indexWidth <= indices.length. Each
// index is checked to be below size, and table holds size * words words:
// the alphabet's bytes divided by the bytes of a word, at least
// size * width of them. out holds count * words words.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
@pragma('vm:unsafe:no-bounds-checks')
void _gather(
  List<int> table,
  int size,
  Uint8List indices,
  int indexWidth,
  List<int> out,
  int words,
) {
  final count = indices.length ~/ indexWidth;
  for (var i = 0, p = 0; i < count; i++, p += indexWidth) {
    final index =
        indexWidth == 1 ? indices[p] : indices[p] | indices[p + 1] << 8;
    if (index >= size) {
      _invalidIndex();
    }
    if (words == 1) {
      out[i] = table[index];
    } else {
      out[2 * i] = table[2 * index];
      out[2 * i + 1] = table[2 * index + 1];
    }
  }
}

@pragma('vm:never-inline')
Never _invalidIndex() => throw const FormatException('Invalid token index');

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
