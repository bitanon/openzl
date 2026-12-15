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
    _decode(table, BackwardBits(bits, 0, bits.length), out, 0, size);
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
  final streams = [
    for (var i = 0; i < 4; i++) BackwardBits(bits, starts[i], starts[i + 1]),
  ];
  for (var i = 0; i < 4; i++) {
    final end = i == 3 ? size : (i + 1) * segment;
    _decode(table, streams[i], out, i * segment, end);
  }
  return out;
}

/// Decodes [size] 16-bit symbols, little-endian, Huffman coded in [bits]:
/// one stream or, if [four], four. Each stream starts with its number of
/// symbols and of bytes, as 32-bit little-endian integers. The [table]
/// must be a wide one.
Uint8List decodeHuffman16(
  HuffmanTable table,
  Uint8List bits,
  int size,
  bool four,
) {
  final out = Uint8List(2 * size);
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
    final log = table.log, codes = table.symbols, lengths = table.bits;
    for (var o = 2 * count; o < 2 * (count + symbols); o += 2) {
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

// Decodes bytes [start] to [end] of [out] from the stream [r], which must
// end there.
void _decode(
  HuffmanTable table,
  BackwardBits r,
  Uint8List out,
  int start,
  int end,
) {
  final log = table.log, symbols = table.symbols, bits = table.bits;
  for (var o = start; o < end; o++) {
    final v = r.peek(log);
    out[o] = symbols[v];
    r.left -= bits[v];
  }
  if (r.left != 0) {
    throw const FormatException('Invalid Huffman bitstream');
  }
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
