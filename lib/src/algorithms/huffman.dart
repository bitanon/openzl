// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'bits.dart';

/// Decodes [size] bytes Huffman coded in [bits] with [table], as Zstandard
/// codes literals: one stream or, if [four], a 6-byte jump table and four
/// streams of a quarter each.
Uint8List decodeHuffman(
  HuffmanTable table,
  Uint8List bits,
  int size,
  bool four,
) {
  final out = Uint8List(size);
  if (!four) {
    _decode(table, bits, 0, bits.length, out, 0, size);
    return out;
  }
  final segment = (size + 3) >>> 2;
  if (bits.length < 10 || 3 * segment > size) {
    throw const FormatException('Invalid Huffman streams');
  }
  final starts = [6, 0, 0, 0, bits.length];
  for (var i = 1; i < 4; i++) {
    starts[i] = starts[i - 1] + (bits[2 * i - 2] | bits[2 * i - 1] << 8);
  }
  if (starts[3] > bits.length) {
    throw const FormatException('Invalid Huffman streams');
  }
  // Each stream must hold its 1 bit before any is decoded.
  for (var i = 0; i < 4; i++) {
    BackwardBits(bits, starts[i], starts[i + 1]);
  }
  for (var i = 0; i < 4; i++) {
    final end = i == 3 ? size : (i + 1) * segment;
    _decode(table, bits, starts[i], starts[i + 1], out, i * segment, end);
  }
  return out;
}

/// Decodes [size] 16-bit symbols, little-endian, Huffman coded in [bits]:
/// one stream or, if [four], four. Each stream starts with its number of
/// symbols and of bytes, as 32-bit little-endian integers. The [table]
/// must be a wide one.
//
// Every index is in range, whatever [bits] holds: `codes[v]` and
// `lengths[v]` as in [_decode]; `out[o + 1]`, o counting to twice the
// symbols of the streams so far, checked to be at most [size]; and
// `bits[q]` as in [_decode], within the stream's bytes, checked to lie in
// [bits].
@pragma('vm:unsafe:no-bounds-checks')
Uint8List decodeHuffman16(
  HuffmanTable table,
  Uint8List bits,
  int size,
  bool four,
) {
  final out = Uint8List(2 * size);
  final log = table.log, lengths = table.bits, mask = (1 << log) - 1;
  final codes = table.symbols as Uint16List;
  var pos = 0, count = 0;
  for (var i = four ? 4 : 1; i > 0; i--) {
    if (bits.length - pos < 8) {
      throw const FormatException('Invalid Huffman streams');
    }
    final symbols = _le32(bits, pos), length = _le32(bits, pos + 4);
    pos += 8;
    if (length > bits.length - pos || symbols > size - count) {
      throw const FormatException('Invalid Huffman streams');
    }
    final r = BackwardBits(bits, pos, pos + length);
    var o = 2 * count;
    final stop = 2 * (count + symbols);
    // As in [_decode], from a window refilled to 24 bits, which holds one
    // code of up to 20.
    final left = r.left;
    var q = pos + (left >>> 3) - 1, avail = left & 7;
    var window = avail == 0 ? 0 : bits[q + 1] & ((1 << avail) - 1);
    while (q >= pos + 2 && o < stop) {
      while (avail < 24) {
        window = (window & ((1 << avail) - 1)) << 8 | bits[q--];
        avail += 8;
      }
      final v = (window >>> (avail - log)) & mask, symbol = codes[v];
      out[o] = symbol;
      out[o + 1] = symbol >>> 8;
      o += 2;
      avail -= lengths[v];
    }
    r.left = 8 * (q + 1 - pos) + avail;
    for (; o < stop; o += 2) {
      final v = r.peek(log);
      final symbol = codes[v];
      out[o] = symbol;
      out[o + 1] = symbol >>> 8;
      r.left -= lengths[v];
    }
    if (r.left != 0) {
      throw const FormatException('Invalid Huffman bitstream');
    }
    pos += length;
    count += symbols;
  }
  if (count != size || pos != bits.length) {
    throw const FormatException('Invalid Huffman streams');
  }
  return out;
}

int _le32(Uint8List data, int p) =>
    data[p] | data[p + 1] << 8 | data[p + 2] << 16 | data[p + 3] << 24;

// Decodes bytes [start] to [end] of [out] from the stream in bytes [from]
// to [to] of [data], which must end there; [table] is not wide.
//
// Every index is in range, whatever [data] holds:
// - `symbols[v]` and `lengths[v]`: v has `log` bits, and the tables are
//   `1 << log` long;
// - `out[o]`: o counts from [start] to [end], at most the length of [out]
//   for each caller;
// - `data[q]`: [from] to [to] lie in [data], the window starts in byte
//   `from + (left >>> 3)`, at most the last since left counts the bits
//   below the 1 bit, and loads at most three bytes a pass, which runs while
//   q is two bytes above [from].
@pragma('vm:unsafe:no-bounds-checks')
void _decode(
  HuffmanTable table,
  Uint8List data,
  int from,
  int to,
  Uint8List out,
  int start,
  int end,
) {
  final log = table.log, lengths = table.bits, mask = (1 << log) - 1;
  final symbols = table.symbols as Uint8List;
  final r = BackwardBits(data, from, to);
  var o = start;
  // While three whole bytes remain below, the bits come from a window that
  // holds the [avail] bits above byte [q], refilled a byte at a time to at
  // least 24, what two codes of at most 12 bits read; below 2^31, it is
  // exact on the web.
  final left = r.left;
  var q = from + (left >>> 3) - 1, avail = left & 7;
  var window = avail == 0 ? 0 : data[q + 1] & ((1 << avail) - 1);
  while (q >= from + 2 && o + 1 < end) {
    while (avail < 24) {
      window = (window & ((1 << avail) - 1)) << 8 | data[q--];
      avail += 8;
    }
    var v = (window >>> (avail - log)) & mask;
    out[o++] = symbols[v];
    avail -= lengths[v];
    v = (window >>> (avail - log)) & mask;
    out[o++] = symbols[v];
    avail -= lengths[v];
  }
  r.left = 8 * (q + 1 - from) + avail;
  for (; o < end; o++) {
    final v = r.peek(log);
    out[o] = symbols[v];
    r.left -= lengths[v];
  }
  if (r.left != 0) {
    throw const FormatException('Invalid Huffman bitstream');
  }
}

/// The length in bits of the Huffman code of each byte value with a count
/// in [counts], at most [maxBits]; 0 for a byte that does not occur. At
/// least two bytes must occur, and [maxBits] must fit them all.
///
/// The code is complete, as [HuffmanTable] requires: its lengths fill the
/// code space exactly.
Uint8List huffmanLengths(List<int> counts, int maxBits) {
  final symbols = [
    for (var s = 0; s < counts.length; s++)
      if (counts[s] > 0) s,
  ]..sort((a, b) {
      final d = counts[a] - counts[b];
      return d != 0 ? d : a - b;
    });
  // The rarest symbols, then the parents of two nodes each, built in
  // order of weight: the two smallest come from the front of either list.
  final m = symbols.length, nodes = 2 * m - 1;
  final weight = List<int>.filled(nodes, 0), up = List<int>.filled(nodes, 0);
  for (var i = 0; i < m; i++) {
    weight[i] = counts[symbols[i]];
  }
  var leaf = 0, inner = m;
  for (var next = m; next < nodes; next++) {
    for (var k = 0; k < 2; k++) {
      final int pick;
      if (leaf < m && (inner >= next || weight[leaf] <= weight[inner])) {
        pick = leaf++;
      } else {
        pick = inner++;
      }
      up[pick] = next;
      weight[next] += weight[pick];
    }
  }
  // Depths from the root down, as numbers of codes of each length.
  final depth = List<int>.filled(nodes, 0);
  final lengths = List<int>.filled(m + 1, 0);
  var longest = 0;
  for (var i = nodes - 2; i >= 0; i--) {
    depth[i] = depth[up[i]] + 1;
    if (i < m) {
      lengths[depth[i]]++;
      if (depth[i] > longest) {
        longest = depth[i];
      }
    }
  }
  // Codes past the limit move up in pairs: one takes its parent's place,
  // and the other joins a shorter code moved one level down.
  for (var i = longest; i > maxBits; i--) {
    while (lengths[i] > 0) {
      var j = i - 2;
      while (lengths[j] == 0) {
        j--;
      }
      lengths[i] -= 2;
      lengths[i - 1]++;
      lengths[j + 1] += 2;
      lengths[j]--;
    }
  }
  // The most frequent symbols take the shortest codes.
  final out = Uint8List(counts.length);
  var length = 1;
  for (var i = m - 1; i >= 0; i--) {
    while (lengths[length] == 0) {
      length++;
    }
    out[symbols[i]] = length;
    lengths[length]--;
  }
  return out;
}

/// The weights of the code [lengths], as [HuffmanTable] reads them: `log +
/// 1 - length` for the longest length `log`, 0 for an absent symbol, up to
/// the last symbol present.
Uint8List huffmanWeights(Uint8List lengths) {
  var log = 0, last = 0;
  for (var s = 0; s < lengths.length; s++) {
    if (lengths[s] != 0) {
      last = s;
      if (lengths[s] > log) {
        log = lengths[s];
      }
    }
  }
  final weights = Uint8List(last + 1);
  for (var s = 0; s <= last; s++) {
    if (lengths[s] != 0) {
      weights[s] = log + 1 - lengths[s];
    }
  }
  return weights;
}

/// Huffman codes [src], bytes, with the code of [weights], as
/// [decodeHuffman] reads one stream. [bits] is the number of bits the codes
/// take. The last byte holds a 1 bit above the last code.
Uint8List encodeHuffman(Uint8List src, Uint8List weights, int bits) {
  // The codes of the decoding table: longer codes, of lower weights, come
  // first, and the symbols of one length in order.
  final ranks = List<int>.filled(14, 0);
  var sum = 0;
  for (final w in weights) {
    ranks[w]++;
    if (w != 0) {
      sum += 1 << (w - 1);
    }
  }
  final log = sum.bitLength - 1;
  var start = 0;
  for (var w = 1; w <= log + 1; w++) {
    final count = ranks[w];
    ranks[w] = start;
    start += count << (w - 1);
  }
  final codes = Uint16List(256), lengths = Uint8List(256);
  for (var s = 0; s < weights.length; s++) {
    final w = weights[s];
    if (w != 0) {
      codes[s] = ranks[w] >>> (w - 1);
      lengths[s] = log + 1 - w;
      ranks[w] += 1 << (w - 1);
    }
  }
  // The decoder reads from the end, so the last byte goes first. Fewer than
  // 16 bits wait in the accumulator, so it holds at most 28: exact on JS.
  final out = Uint8List((bits + 8) >>> 3);
  var acc = 0, used = 0, p = 0;
  for (var i = src.length - 1; i >= 0; i--) {
    final s = src[i];
    acc |= codes[s] << used;
    used += lengths[s];
    if (used >= 16) {
      out[p++] = acc & 255;
      out[p++] = (acc >>> 8) & 255;
      acc >>>= 16;
      used -= 16;
    }
  }
  acc |= 1 << used;
  for (used++; used > 0; used -= 8) {
    out[p++] = acc & 255;
    acc >>>= 8;
  }
  return out;
}

/// The decoding table of Huffman weights, one per symbol, 0 if absent. A
/// weight `w` stands for a code of `log + 1 - w` bits.
final class HuffmanTable {
  /// The table of byte [weights], or with [wide] of up to 65536 16-bit
  /// symbols and codes of up to 20 bits instead of 12.
  HuffmanTable(Uint8List weights, {bool wide = false}) {
    final maxLog = wide ? 20 : 12;
    final n = weights.length;
    if (n < 2 || n > (wide ? 65536 : 256)) {
      throw const FormatException('Invalid Huffman weights');
    }
    final ranks = List<int>.filled(maxLog + 2, 0);
    var sum = 0;
    for (final w in weights) {
      if (w > maxLog) {
        throw const FormatException('Invalid Huffman weights');
      }
      ranks[w]++;
      if (w != 0) {
        sum += 1 << (w - 1);
      }
    }
    // The sum may pass 32 bits, so its size is checked first.
    log = sum > 1 << maxLog ? maxLog + 1 : sum.bitLength - 1;
    if (ranks[0] > n - 2 || log > maxLog || sum & (sum - 1) != 0) {
      throw const FormatException('Invalid Huffman weights');
    }
    // Longer codes, of lower weights, come first.
    var start = 0;
    for (var w = 1; w <= log + 1; w++) {
      final count = ranks[w];
      ranks[w] = start;
      start += count << (w - 1);
    }
    symbols = wide ? Uint16List(1 << log) : Uint8List(1 << log);
    bits = Uint8List(1 << log);
    for (var s = 0; s < n; s++) {
      final w = weights[s];
      if (w != 0) {
        final first = ranks[w], length = 1 << (w - 1);
        symbols.fillRange(first, first + length, s);
        bits.fillRange(first, first + length, log + 1 - w);
        ranks[w] = first + length;
      }
    }
  }

  /// The number of bits that index the table.
  late final int log;

  /// The symbol, by the next [log] bits.
  late final List<int> symbols;

  /// The length of the code, by the next [log] bits.
  late final Uint8List bits;
}
