// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// The largest block PIVCO Huffman decodes at once.
const pivcoMaxBlock = 1 << 28;

/// Decodes [size] bytes of PIVCO Huffman, in blocks of [block] bytes, from
/// [bits] with the Huffman [weights] of the bytes. [size] is not zero.
///
/// PIVCO Huffman walks the code tree of the weights instead of reading
/// codewords. Each internal node stores a bitmap of which of its outputs
/// come from its right child; each leaf of 2^d equal-length codes stores
/// d-bit indices into its symbols. Throws [FormatException] if the weights
/// do not make a complete code, or the bits do not match the tree.
Uint8List decodePivco(Uint8List weights, Uint8List bits, int size, int block) {
  final decoder = _PivcoDecoder(weights, bits);
  final out = Uint8List(size);
  final scratch = size < block ? size : block;
  final a = Uint8List(scratch), b = Uint8List(scratch);
  for (var off = 0; off < size; off += block) {
    final count = size - off < block ? size - off : block;
    final symbol =
        decoder.node(0, 0, decoder.ranks, count, out, off, a, 0, b, 0);
    if (symbol >= 0) {
      out.fillRange(off, off + count, symbol);
    }
  }
  if ((decoder.pos + 7) ~/ 8 != bits.length) {
    throw const FormatException('Invalid PIVCO Huffman');
  }
  return out;
}

// The code tree of the weights, in rank order: codes from shortest to
// longest, and equal lengths by symbol, with runs of 2^d codes of one
// length merged into flat leaves. Decodes from a bit cursor.
final class _PivcoDecoder {
  _PivcoDecoder(Uint8List weights, this.bits) {
    var sum = 0;
    for (var i = 0; i < weights.length; i++) {
      final w = weights[i];
      if (w > 12) {
        throw const FormatException('Invalid PIVCO Huffman');
      }
      sum += (1 << w) >> 1;
    }
    final log = sum.bitLength - 1;
    if (sum == 0 || sum & (sum - 1) != 0 || log > 12) {
      throw const FormatException('Invalid PIVCO Huffman');
    }
    // The leaves of each weight: the symbols of that weight, one leaf each.
    final leaves = [for (var w = 0; w <= log + 1; w++) <List<int>>[]];
    for (var s = 0; s < weights.length; s++) {
      if (weights[s] != 0) {
        leaves[weights[s]].add([s]);
      }
    }
    // From the shortest codes, while more than two leaves remain, the
    // last 2^k leaves of a weight become one flat leaf, of k more.
    for (var w = log; w > 0; w--) {
      final level = leaves[w];
      while (level.length > 2) {
        final k = level.length.bitLength - 1;
        final start = level.length - (1 << k);
        leaves[w + k]
            .add([for (var i = start; i < level.length; i++) ...level[i]]);
        level.length = start;
      }
    }
    var min = 1;
    while (leaves[min].isEmpty) {
      min++;
    }
    final levels = log + 2 - min;
    // Canonical codewords, left-aligned to 16 bits.
    var rank = 0, code = 0;
    for (var level = 0; level < levels; level++) {
      for (final leaf in leaves[log + 1 - level]) {
        final depth = leaf.length.bitLength - 1, length = level + depth;
        for (var i = 0; i < leaf.length; i++) {
          _symbols[rank + i] = leaf[i];
          _depths[rank + i] = depth;
          _codes[rank + i] =
              length == 0 ? 0 : (code << depth) + i << 16 - length;
        }
        rank += leaf.length;
        code++;
      }
      code <<= 1;
    }
    ranks = rank;
  }

  final Uint8List bits;
  final _symbols = Uint8List(256), _depths = Uint8List(256);
  final _codes = Uint16List(256);

  /// The number of symbols in the code.
  late final int ranks;

  /// The bits read so far.
  var pos = 0;

  /// Decodes [count] bytes of the node of ranks [first] to [end] at
  /// [level] into [out] at [o]. Its children decode into [s1] at [p],
  /// with [s2] at [q] for theirs. Returns the symbol of a single-symbol
  /// leaf, which writes nothing, or -1.
  int node(
    int level,
    int first,
    int end,
    int count,
    Uint8List out,
    int o,
    Uint8List s1,
    int p,
    Uint8List s2,
    int q,
  ) {
    final depth = _depths[first];
    if (1 << depth == end - first) {
      if (depth == 0) {
        return _symbols[first];
      }
      _flat(out, o, count, _aligned(count * depth), depth, first);
      return -1;
    }
    // The first rank whose codeword has the bit of this level set.
    final mask = 0x8000 >> level;
    var split = first + 1;
    while (_codes[split] & mask == 0) {
      split++;
    }
    final at = _aligned(count);
    final constant = split - first == 1 && end - split == 1;
    var ones = 0;
    if (!constant) {
      ones = _read(count.bitLength);
      if (ones > count || _ones(at, count) != ones) {
        throw const FormatException('Invalid PIVCO Huffman');
      }
    }
    final zeros = count - ones;
    final left = node(level + 1, first, split, zeros, s1, p, s2, q, s1, p);
    final right =
        node(level + 1, split, end, ones, s1, p + zeros, s2, q, s1, p + zeros);
    if (constant) {
      _pick(out, o, count, at, left, right);
    } else {
      _merge(out, o, count, at, s1, p, left, p + zeros);
    }
    return -1;
  }

  // Skips to a byte boundary and past [count] bits. Returns the byte
  // they start at.
  int _aligned(int count) {
    final at = (pos + 7) ~/ 8;
    if (count > (bits.length - at) * 8) {
      throw const FormatException('Invalid PIVCO Huffman');
    }
    pos = at * 8 + count;
    return at;
  }

  // Reads a [count]-bit integer, at most 29 bits, least significant bit
  // first.
  int _read(int count) {
    if (pos + count > bits.length * 8) {
      throw const FormatException('Invalid PIVCO Huffman');
    }
    var value = 0;
    for (var got = 0; got < count;) {
      final shift = pos & 7,
          take = 8 - shift < count - got ? 8 - shift : count - got;
      value |= (bits[pos >> 3] >> shift & (1 << take) - 1) << got;
      got += take;
      pos += take;
    }
    return value;
  }

  // The number of set bits among the [count] bits at byte [at].
  int _ones(int at, int count) {
    var ones = 0;
    for (var i = 0; i < count; i += 8) {
      var v = bits[at + (i >> 3)];
      if (count - i < 8) {
        v &= (1 << count - i) - 1;
      }
      v -= v >> 1 & 0x55;
      v = (v & 0x33) + (v >> 2 & 0x33);
      ones += (v + (v >> 4)) & 0x0f;
    }
    return ones;
  }

  // Writes [count] symbols of the flat leaf at rank [first], from their
  // [depth]-bit indices at byte [at].
  void _flat(Uint8List out, int o, int count, int at, int depth, int first) {
    final mask = (1 << depth) - 1;
    var acc = 0, have = 0, j = at;
    for (var i = o; i < o + count; i++) {
      if (have < depth) {
        acc |= bits[j++] << have;
        have += 8;
      }
      out[i] = _symbols[first + (acc & mask)];
      acc >>= depth;
      have -= depth;
    }
  }

  // Writes [left] or [right] per bit of the bitmap at byte [at].
  void _pick(Uint8List out, int o, int count, int at, int left, int right) {
    for (var i = 0; i < count; i += 8) {
      var v = bits[at + (i >> 3)];
      final n = count - i < 8 ? count - i : 8;
      for (var t = o + i; t < o + i + n; t++, v >>= 1) {
        out[t] = v & 1 == 0 ? left : right;
      }
    }
  }

  // Interleaves the left output, a vector at [l] in [src] or the symbol
  // [left], with the right one at [r] per bit of the bitmap at byte [at].
  void _merge(
    Uint8List out,
    int o,
    int count,
    int at,
    Uint8List src,
    int l,
    int left,
    int r,
  ) {
    for (var i = 0; i < count; i += 8) {
      var v = bits[at + (i >> 3)];
      final n = count - i < 8 ? count - i : 8;
      if (left >= 0) {
        for (var t = o + i; t < o + i + n; t++, v >>= 1) {
          out[t] = v & 1 != 0 ? src[r++] : left;
        }
      } else {
        for (var t = o + i; t < o + i + n; t++, v >>= 1) {
          out[t] = v & 1 != 0 ? src[r++] : src[l++];
        }
      }
    }
  }
}
