// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/limits.dart';
import '../core/reader.dart';
import 'fse.dart';
import 'huffman.dart';

/// Decodes the entropy format of versions before 15, which standard
/// transforms 15 to 17 store: elements of [width] bytes, Huffman or FSE
/// coded, stored, constant or bit-packed, or blocks of these. FSE uses
/// [states] interleaved states. Writes at most [limit] bytes and charges
/// the decoding tables to [budget].
Uint8List decodeLegacyEntropy(
  Uint8List data,
  int width,
  int states,
  int limit,
  WorkBudget budget,
) {
  if (data.isEmpty) {
    return Uint8List(0);
  }
  final r = ByteReader(data);
  final out = _Container(r, width, states, budget).read(limit ~/ width, 64);
  if (r.pos != data.length) {
    throw const FormatException('Invalid entropy stream');
  }
  return out;
}

// Reads blocks of the entropy format from [r].
final class _Container {
  _Container(this.r, this.width, this.states, this.budget);

  final ByteReader r;
  final int width, states;
  final WorkBudget budget;

  // Reads a block of at most [capacity] elements, which may hold blocks
  // nested [depth] deep.
  Uint8List read(int capacity, int depth) {
    final first = r.byte();
    switch (first & 7) {
      // Huffman or FSE: a 16-bit header with the low bits of both sizes.
      case 0 || 1:
        final header = first | r.byte() << 8;
        var size = header >>> 7 & 31, length = header >>> 12;
        if (header & 64 != 0) {
          size += r.varint() * 32;
          length += r.varint() * 16;
        }
        _fits(size, capacity);
        final bits = r.take(length);
        if (first & 7 == 1) {
          return _fse(bits, size);
        }
        if (header & 32 != 0) {
          throw const FormatException('Unsupported Huffman format');
        }
        return width == 2 ? _huffman16(bits, size) : _huffman(bits, size);
      // Constant or stored elements.
      case 2 || 3:
        var size = first >>> 3 & 15;
        if (first & 128 != 0) {
          size += r.varint() * 16;
        }
        _fits(size, capacity);
        if (width & (width - 1) != 0 || width > 8) {
          throw const FormatException('Invalid element width');
        }
        if (first & 7 == 3) {
          return Uint8List.fromList(r.take(size * width));
        }
        final value = r.take(width), out = Uint8List(size * width);
        for (var i = 0; i < out.length; i += width) {
          out.setAll(i, value);
        }
        return out;
      case 4:
        final bits = first >>> 3, size = r.varint();
        _fits(size, capacity);
        if (width > 2 || bits >= 8 * width) {
          throw const FormatException('Invalid element width');
        }
        return _unpack(r.take((size * bits + 7) >>> 3), size, bits);
      // Blocks, each of at least one element.
      case 5:
        var count = first >>> 3 & 15;
        if (first & 128 != 0) {
          count += r.varint() * 16;
        }
        if (depth == 0 || count > r.data.length - r.pos) {
          throw const FormatException('Invalid entropy stream');
        }
        final out = BytesBuilder(copy: false);
        for (var i = 0; i < count; i++) {
          final block = read(capacity - out.length ~/ width, depth - 1);
          if (block.isEmpty) {
            throw const FormatException('Invalid entropy stream');
          }
          out.add(block);
        }
        return out.takeBytes();
      default:
        throw const FormatException('Invalid entropy stream');
    }
  }

  // Decodes [size] bytes coded as FSE_decompress reads them: normalized
  // counts, then the bitstream.
  Uint8List _fse(Uint8List data, int size) {
    if (width != 1) {
      throw const FormatException('Invalid element width');
    }
    final (counts, log, used) = readFseHeader(data);
    budget.charge(1 << log);
    final bits = Uint8List.sublistView(data, used);
    final out = decodeFseUpTo(counts, bits, states, size);
    if (out.length != size) {
      throw const FormatException('Invalid FSE bitstream');
    }
    return out;
  }

  // Decodes [size] bytes as HUF_decompress does: stored when as long,
  // constant when one byte long, else the weights of the codes and four
  // streams.
  Uint8List _huffman(Uint8List data, int size) {
    if (width != 1) {
      throw const FormatException('Invalid element width');
    }
    if (size == 0 || data.isEmpty || data.length > size) {
      throw const FormatException('Invalid Huffman streams');
    }
    if (data.length == size) {
      return Uint8List.fromList(data);
    }
    if (data.length == 1) {
      return Uint8List(size)..fillRange(0, size, data[0]);
    }
    final (weights, used) = _weights(data);
    if (used >= data.length) {
      throw const FormatException('Invalid Huffman streams');
    }
    final table = HuffmanTable(weights);
    budget.charge(table.bits.length);
    return decodeHuffman(table, Uint8List.sublistView(data, used), size, true);
  }

  // Decodes [size] 16-bit symbols, little-endian: constant, stored, or
  // Huffman coded with a table log, the largest symbol and the weights of
  // the codes, which are themselves in the entropy format.
  Uint8List _huffman16(Uint8List data, int size) {
    final r = ByteReader(data);
    final Uint8List out;
    switch (r.byte()) {
      case 0:
        final log = r.byte(), symbols = r.byte() | r.byte() << 8;
        if (log == 0 || log > 20) {
          throw const FormatException('Invalid Huffman weights');
        }
        final weights = _Container(r, 1, 2, budget).read(symbols + 1, 64);
        if (weights.length != symbols + 1) {
          throw const FormatException('Invalid Huffman weights');
        }
        final table = HuffmanTable(weights, wide: true);
        if (table.log != log) {
          throw const FormatException('Invalid Huffman weights');
        }
        budget.charge(table.bits.length);
        final four = r.byte() != 0;
        final bits = Uint8List.sublistView(data, r.pos);
        return decodeHuffman16(table, bits, size, four);
      case 1:
        _same(r.varint(), size);
        out = Uint8List.fromList(r.take(2 * size));
      case 2:
        _same(r.varint(), size);
        final low = r.byte(), high = r.byte();
        out = Uint8List(2 * size);
        for (var i = 0; i < out.length; i += 2) {
          out[i] = low;
          out[i + 1] = high;
        }
      default:
        throw const FormatException('Invalid Huffman streams');
    }
    if (r.pos != data.length) {
      throw const FormatException('Invalid Huffman streams');
    }
    return out;
  }

  // Unpacks [size] values of [bits] bits, low bits first, into elements.
  Uint8List _unpack(Uint8List packed, int size, int bits) {
    final out = Uint8List(size * width), mask = (1 << bits) - 1;
    var acc = 0, have = 0, p = 0;
    for (var i = 0; i < out.length; i += width) {
      while (have < bits) {
        acc |= packed[p++] << have;
        have += 8;
      }
      final value = acc & mask;
      acc >>>= bits;
      have -= bits;
      out[i] = value;
      if (width == 2) {
        out[i + 1] = value >>> 8;
      }
    }
    return out;
  }
}

// Reads the weights of Huffman codes as HUF_readStats does: packed four
// bits each, or FSE coded, without the last, which completes a power of
// two. Returns the weights and the number of bytes read.
(Uint8List, int) _weights(Uint8List data) {
  final header = data[0];
  final Uint8List weights;
  final int used;
  if (header >= 128) {
    final count = header - 127;
    used = 1 + (count + 1) ~/ 2;
    if (used > data.length) {
      throw const FormatException('Invalid Huffman weights');
    }
    weights = Uint8List(count + 1);
    for (var i = 0; i < count; i++) {
      final b = data[1 + i ~/ 2];
      weights[i] = i.isEven ? b >>> 4 : b & 15;
    }
  } else {
    used = 1 + header;
    if (used > data.length) {
      throw const FormatException('Invalid Huffman weights');
    }
    final coded = Uint8List.sublistView(data, 1, used);
    final (counts, log, length) = readFseHeader(coded);
    if (log > 6) {
      throw const FormatException('Invalid Huffman weights');
    }
    final bits = Uint8List.sublistView(coded, length);
    final decoded = decodeFseUpTo(counts, bits, 2, 255);
    weights = Uint8List(decoded.length + 1)..setAll(0, decoded);
  }
  final n = weights.length - 1;
  var total = 0, ones = 0;
  for (var i = 0; i < n; i++) {
    final w = weights[i];
    if (w > 12) {
      throw const FormatException('Invalid Huffman weights');
    }
    total += (1 << w) >>> 1;
    if (w == 1) {
      ones++;
    }
  }
  final log = total.bitLength, rest = (1 << log) - total;
  if (total == 0 || log > 12 || rest & (rest - 1) != 0) {
    throw const FormatException('Invalid Huffman weights');
  }
  weights[n] = rest.bitLength;
  if (rest == 1) {
    ones++;
  }
  // The two longest codes come in pairs.
  if (ones < 2 || ones.isOdd) {
    throw const FormatException('Invalid Huffman weights');
  }
  return (weights, used);
}

// Throws unless a block of [size] elements fits in [capacity].
void _fits(int size, int capacity) {
  if (size > capacity) {
    throw const FormatException('OpenZL output exceeds limit');
  }
}

// Throws unless a stream holds the [size] elements its block declares.
void _same(int count, int size) {
  if (count != size) {
    throw const FormatException('Invalid Huffman streams');
  }
}
