// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'bits.dart';

/// Reads FSE normalized counts as Zstandard writes them, from all of
/// [data]. Returns one count per symbol, at most 256; -1 marks a symbol
/// of probability below one.
List<int> readFseCounts(Uint8List data) {
  var pos = 0;
  var bits = _forward(data, pos, 4) + 5;
  pos += 4;
  if (bits > 15) {
    throw const FormatException('Invalid FSE counts');
  }
  var remaining = (1 << bits) + 1, threshold = 1 << bits;
  bits++;
  final counts = <int>[];
  var zero = false;
  while (true) {
    if (zero) {
      // Runs of zero counts: 2-bit repeat codes, 3 meaning more follow.
      int repeat;
      do {
        repeat = _forward(data, pos, 2);
        pos += 2;
        for (var i = 0; i < repeat; i++) {
          counts.add(0);
        }
        if (counts.length >= 256) {
          throw const FormatException('Invalid FSE counts');
        }
      } while (repeat == 3);
    }
    final max = 2 * threshold - 1 - remaining;
    var count = _forward(data, pos, bits);
    if (count & (threshold - 1) < max) {
      count &= threshold - 1;
      pos += bits - 1;
    } else {
      if (count >= threshold) {
        count -= max;
      }
      pos += bits;
    }
    count--;
    remaining -= count < 0 ? -count : count;
    counts.add(count);
    zero = count == 0;
    if (remaining < threshold) {
      if (remaining <= 1) {
        break;
      }
      bits = remaining.bitLength;
      threshold = 1 << (bits - 1);
    }
    if (counts.length >= 256) {
      break;
    }
  }
  if (remaining != 1 || (pos + 7) >>> 3 != data.length) {
    throw const FormatException('Invalid FSE counts');
  }
  return counts;
}

// The [count] bits, at most 16, at bit [pos] of [data], low bits first;
// bits past the end read as zeros.
int _forward(Uint8List data, int pos, int count) {
  var p = pos >>> 3, word = 0;
  for (var shift = 0; shift < 24 && p < data.length; shift += 8, p++) {
    word |= data[p] << shift;
  }
  return (word >>> (pos & 7)) & ((1 << count) - 1);
}

/// Decodes [size] bytes FSE coded in [bits] with [states] interleaved
/// states, 2 or 4, and the normalized [counts], 16-bit little-endian.
Uint8List decodeFse(Uint8List counts, Uint8List bits, int states, int size) {
  final table = _FseTable(counts);
  final log = table.log, symbols = table.symbols;
  final nbBits = table.bits, next = table.next;
  final r = BackwardBits(bits, 0, bits.length);
  final state = [for (var i = 0; i < states; i++) r.read(log)];
  final out = Uint8List(size);
  var op = 0, i = 0;
  while (r.left > 0 && op < size) {
    final k = i++ % states, u = state[k];
    out[op++] = symbols[u];
    state[k] = next[u] + r.read(nbBits[u]);
  }
  if (r.left != 0) {
    throw const FormatException('Invalid FSE bitstream');
  }
  // Every bit is read: states advance while they need no more bits, then
  // the other states give their last symbol.
  while (op < size) {
    final k = i++ % states, u = state[k];
    out[op++] = symbols[u];
    state[k] = next[u];
    if (nbBits[u] != 0) {
      break;
    }
  }
  if (size - op != states - 1) {
    throw const FormatException('Invalid FSE bitstream');
  }
  while (op < size) {
    out[op++] = symbols[state[i++ % states]];
  }
  return out;
}

// The FSE decoding table of normalized counts.
final class _FseTable {
  _FseTable(Uint8List counts) {
    final n = counts.length ~/ 2;
    if (n < 2 || n > 256) {
      throw const FormatException('Invalid FSE counts');
    }
    final norm = List<int>.filled(n, 0);
    var sum = 0;
    for (var s = 0; s < n; s++) {
      var v = counts[2 * s] | counts[2 * s + 1] << 8;
      if (v >= 0x8000) {
        v -= 0x10000;
      }
      if (v < -1) {
        throw const FormatException('Invalid FSE counts');
      }
      norm[s] = v;
      sum += v < 0 ? 1 : v;
    }
    log = sum.bitLength - 1;
    if (sum & (sum - 1) != 0 || log < 5 || log > 12) {
      throw const FormatException('Invalid FSE counts');
    }
    final size = 1 << log, mask = size - 1;
    symbols = Uint8List(size);
    bits = Uint8List(size);
    next = Uint16List(size);
    // Symbols below probability one go at the top of the table.
    final rank = List<int>.filled(n, 0);
    var high = mask;
    for (var s = 0; s < n; s++) {
      if (norm[s] < 0) {
        symbols[high--] = s;
        rank[s] = 1;
      } else {
        rank[s] = norm[s];
      }
    }
    // The step is odd, so the walk visits every slot once and, as the
    // counts fill the slots below the top, it ends where it began.
    final step = (size >>> 1) + (size >>> 3) + 3;
    var position = 0;
    for (var s = 0; s < n; s++) {
      for (var i = 0; i < norm[s]; i++) {
        symbols[position] = s;
        do {
          position = (position + step) & mask;
        } while (position > high);
      }
    }
    for (var u = 0; u < size; u++) {
      final state = rank[symbols[u]]++;
      final b = log + 1 - state.bitLength;
      bits[u] = b;
      next[u] = (state << b) - size;
    }
  }

  late final int log;
  late final Uint8List symbols, bits;
  late final Uint16List next;
}
