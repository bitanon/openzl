// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'bits.dart';

/// Reads FSE normalized counts as Zstandard writes them, from all of
/// [data]. Returns one count per symbol, at most 256; -1 marks a symbol
/// of probability below one.
List<int> readFseCounts(Uint8List data) {
  final (counts, _, length) = readFseHeader(data);
  if (length != data.length) {
    throw const FormatException('Invalid FSE counts');
  }
  return counts;
}

/// Reads FSE normalized counts from the start of [data], as
/// [readFseCounts] does. Returns the counts, the log of the table size and
/// the number of bytes read.
(List<int>, int, int) readFseHeader(Uint8List data) {
  var pos = 0;
  var bits = _forward(data, pos, 4) + 5;
  final log = bits;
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
  final length = (pos + 7) >>> 3;
  if (remaining != 1 || length > data.length) {
    throw const FormatException('Invalid FSE counts');
  }
  return (counts, log, length);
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
  final n = counts.length ~/ 2;
  if (n > 256) {
    throw const FormatException('Invalid FSE counts');
  }
  final norm = [
    for (var s = 0; s < n; s++)
      ((counts[2 * s] | counts[2 * s + 1] << 8) ^ 0x8000) - 0x8000,
  ];
  final out = _decode(_FseTable(norm), bits, states, size);
  if (out.length != size) {
    throw const FormatException('Invalid FSE bitstream');
  }
  return out;
}

/// Decodes the bytes FSE coded in [bits] with [states] interleaved states
/// and the normalized [counts] of [readFseHeader], as many as the stream
/// holds, at most [capacity].
Uint8List decodeFseUpTo(
  List<int> counts,
  Uint8List bits,
  int states,
  int capacity,
) =>
    _decode(_FseTable(counts), bits, states, capacity);

// Decodes with [states] interleaved states, 2 or 4.
//
// Every index is in range, whatever [bits] holds:
// - a state is below the table size: it starts as `log` bits, and moves
//   to `next[u]` plus fewer than `bits[u]` bits, which [_FseTable] builds
//   to stay below the size from every slot;
// - `state[i & mask]`: [states] long;
// - `out[op]`: each write follows a check of op against [capacity];
// - `bits[q]`: the window starts in byte `left >>> 3`, at most the last
//   since left counts the bits below the 1 bit, and loads at most three
//   bytes a pass, which runs while q >= 2.
@pragma('vm:unsafe:no-bounds-checks')
Uint8List _decode(_FseTable table, Uint8List bits, int states, int capacity) {
  final log = table.log, symbols = table.symbols;
  final nbBits = table.bits, next = table.next;
  final r = BackwardBits(bits, 0, bits.length);
  final state = Uint16List(states), mask = states - 1;
  for (var k = 0; k < states; k++) {
    state[k] = r.read(log);
  }
  final out = Uint8List(capacity);
  var op = 0, i = 0;
  // While three whole bytes remain below, the bits come from a window that
  // holds the [avail] bits above byte [q], refilled a byte at a time to at
  // least 24, what two states read at most; below 2^31, it is exact on the
  // web.
  var left = r.left;
  if (left > 0) {
    var q = (left >>> 3) - 1, avail = left & 7;
    var window = avail == 0 ? 0 : bits[q + 1] & ((1 << avail) - 1);
    while (q >= 2 && op + 1 < capacity) {
      while (avail < 24) {
        window = (window & ((1 << avail) - 1)) << 8 | bits[q--];
        avail += 8;
      }
      var k = i++ & mask, u = state[k], b = nbBits[u];
      out[op++] = symbols[u];
      avail -= b;
      state[k] = next[u] + ((window >>> avail) & ((1 << b) - 1));
      k = i++ & mask;
      u = state[k];
      b = nbBits[u];
      out[op++] = symbols[u];
      avail -= b;
      state[k] = next[u] + ((window >>> avail) & ((1 << b) - 1));
    }
    r.left = 8 * (q + 1) + avail;
  }
  while (r.left > 0 && op < capacity) {
    final k = i++ & mask, u = state[k];
    out[op++] = symbols[u];
    state[k] = next[u] + r.read(nbBits[u]);
  }
  if (r.left != 0) {
    throw const FormatException('Invalid FSE bitstream');
  }
  // Every bit is read: states advance while they need no more bits, then
  // the other states give their last symbol.
  while (op < capacity) {
    final k = i++ & mask, u = state[k];
    out[op++] = symbols[u];
    state[k] = next[u];
    if (nbBits[u] != 0) {
      break;
    }
  }
  if (capacity - op < states - 1) {
    throw const FormatException('Invalid FSE bitstream');
  }
  for (var j = 1; j < states; j++) {
    out[op++] = symbols[state[i++ & mask]];
  }
  return op == capacity ? out : Uint8List.sublistView(out, 0, op);
}

/// The table log to FSE code [n] bytes whose largest is [maxSymbol], at
/// least 1, as Zstandard's `FSE_optimalTableLog` picks it from a limit of
/// 11: small enough for the counts to pay off, large enough for every
/// symbol.
int fseTableLog(int n, int maxSymbol) {
  var log = 11;
  final fromSize = (n - 1).bitLength - 3;
  if (fromSize < log) {
    log = fromSize;
  }
  final fromSymbols = maxSymbol.bitLength + 1, fromBytes = n.bitLength;
  final least = fromSymbols < fromBytes ? fromSymbols : fromBytes;
  if (least > log) {
    log = least;
  }
  return log < 5 ? 5 : (log > 12 ? 12 : log);
}

/// The [counts] of [total] bytes scaled to sum to `1 << log`, each byte
/// that occurs at least 1, up to the last byte that occurs. At least two
/// bytes must occur, and the table must have a slot for each.
List<int> fseNormalize(List<int> counts, int total, int log) {
  final size = 1 << log;
  var last = 0;
  for (var s = 0; s < counts.length; s++) {
    if (counts[s] != 0) {
      last = s;
    }
  }
  final norm = List<int>.filled(last + 1, 0);
  // How far each rounded count falls short of its exact share.
  final short = List<double>.filled(last + 1, 0);
  var sum = 0;
  for (var s = 0; s <= last; s++) {
    final c = counts[s];
    if (c != 0) {
      final exact = c * size / total;
      final q = exact < 1 ? 1 : exact.floor();
      norm[s] = q;
      short[s] = exact / q;
      sum += q;
    }
  }
  if (sum < size) {
    // A slot costs a count the more bits, the further it falls short.
    final order = [
      for (var s = 0; s <= last; s++)
        if (norm[s] != 0) s,
    ]..sort((a, b) => short[b].compareTo(short[a]));
    for (var i = 0; sum < size; i++, sum++) {
      norm[order[i % order.length]]++;
    }
  }
  while (sum > size) {
    // Rare bytes took more slots than their share: take them back from
    // the most frequent, which lose the least.
    var largest = 0;
    for (var s = 1; s <= last; s++) {
      if (norm[s] > norm[largest]) {
        largest = s;
      }
    }
    norm[largest]--;
    sum--;
  }
  return norm;
}

/// The normalized counts [norm] of a table of `1 << log` slots, written as
/// Zstandard writes them and [readFseCounts] reads them.
Uint8List writeFseCounts(List<int> norm, int log) {
  final out = <int>[];
  var acc = 0, used = 0;
  // Fewer than 8 bits wait, so the accumulator stays below 24 bits.
  void put(int value, int bits) {
    acc |= value << used;
    used += bits;
    while (used >= 8) {
      out.add(acc & 255);
      acc >>>= 8;
      used -= 8;
    }
  }

  put(log - 5, 4);
  var remaining = (1 << log) + 1, threshold = 1 << log, bits = log + 1;
  var zero = false;
  for (var s = 0; s < norm.length && remaining > 1;) {
    if (zero) {
      // A run of zero counts: 2-bit repeat codes, 3 meaning more follow.
      var run = 0;
      while (norm[s + run] == 0) {
        run++;
      }
      s += run;
      for (; run >= 3; run -= 3) {
        put(3, 2);
      }
      put(run, 2);
    }
    final count = norm[s++];
    final max = 2 * threshold - 1 - remaining;
    remaining -= count;
    var value = count + 1;
    if (value >= threshold) {
      value += max;
    }
    put(value, value < max ? bits - 1 : bits);
    zero = count == 0;
    while (remaining < threshold) {
      bits--;
      threshold >>>= 1;
    }
  }
  if (used > 0) {
    out.add(acc);
  }
  return Uint8List.fromList(out);
}

/// FSE codes [src] with the normalized counts [norm], none negative, in
/// [states] interleaved states, 2 or 4, as [decodeFse] reads them. [src]
/// holds more bytes than [states], each with a count; a byte without one
/// is coded wrongly.
///
/// Byte `j` goes to state `j % states`. The decoder reads the bits from
/// the end, so the encoder starts with the last bytes: each state starts
/// as the first slot of its last byte, then each earlier byte writes the
/// low bits of its state and moves it. The states go last, state 0 at the
/// very end, then a 1 bit.
//
// Every index is in range, whatever [src] holds:
// - `src[j]` and `lanes[j & mask]`: j counts below the length of [src],
//   checked to exceed [states], and the lanes are [states] long;
// - a byte indexes tables of 256;
// - a state x is in [size, 2 * size): the slots hold such states, and of a
//   byte with c slots, x moves to `start[s] + (x >>> b)`, below its last
//   slot, or for a byte without a count, b is 0 and start 0, so to x, in
//   the upper half of the slots;
// - each byte writes at most `log` bits, none without a count, so [out]
//   holds the bits of all bytes and states, the 1 bit, and two bytes to
//   spare for the flushes, 16 bits at a time.
@pragma('vm:unsafe:no-bounds-checks')
Uint8List encodeFse(Uint8List src, List<int> norm, int states) {
  if ((states != 2 && states != 4) || src.length <= states) {
    throw ArgumentError('FSE codes more bytes than its 2 or 4 states');
  }
  final table = _FseTable(norm);
  final log = table.log, size = 1 << log, n = norm.length;
  // The slots of each byte, in the order the decoder ranks them, as states
  // of `log + 1` bits; a byte without a count keeps its state.
  final first = Uint16List(257);
  for (var s = 0; s < n; s++) {
    if (norm[s] < 0) {
      throw ArgumentError('FSE codes no byte of probability below one');
    }
    first[s + 1] = first[s] + norm[s];
  }
  final fill = Uint16List.fromList(first), slots = Uint16List(2 * size);
  for (var u = 0; u < size; u++) {
    slots[fill[table.symbols[u]]++] = size + u;
    slots[size + u] = size + u;
  }
  // A state of [s] with c slots writes m bits from `c << m` up and m - 1
  // below, where m is `log + 1 - (c - 1).bitLength`: `(x + delta[s]) >>
  // 16` bits, as Zstandard counts them. The rank of the state it moves to
  // is what remains, from c up: its slot is at `start[s]` plus that.
  final delta = Int32List(256), start = Int32List(256);
  for (var s = 0; s < n; s++) {
    final c = norm[s];
    if (c > 0) {
      final m = log + 1 - (c - 1).bitLength;
      delta[s] = (m << 16) - (c << m);
      start[s] = first[s] - c;
    }
  }
  final lanes = Uint16List(states), mask = states - 1;
  // Each byte writes at most `log` bits, and the states as many.
  final out = Uint8List(((src.length + states) * log + 8 >>> 3) + 2);
  var acc = 0, used = 0, p = 0;
  final count = src.length;
  for (var j = count - 1; j >= count - states; j--) {
    lanes[j & mask] = slots[first[src[j]]];
  }
  // Fewer than 16 bits wait, so the accumulator stays below 28 bits.
  for (var j = count - states - 1; j >= 0; j--) {
    final s = src[j], k = j & mask, x = lanes[k];
    final b = (x + delta[s]) >>> 16;
    acc |= (x & ((1 << b) - 1)) << used;
    used += b;
    if (used >= 16) {
      out[p++] = acc & 255;
      out[p++] = (acc >>> 8) & 255;
      acc >>>= 16;
      used -= 16;
    }
    lanes[k] = slots[start[s] + (x >>> b)];
  }
  for (var k = states - 1; k >= 0; k--) {
    acc |= (lanes[k] - size) << used;
    used += log;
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
  return Uint8List.sublistView(out, 0, p);
}

// The FSE decoding table of normalized counts.
final class _FseTable {
  _FseTable(List<int> norm) {
    final n = norm.length;
    if (n < 2 || n > 256) {
      throw const FormatException('Invalid FSE counts');
    }
    var sum = 0;
    for (final v in norm) {
      if (v < -1) {
        throw const FormatException('Invalid FSE counts');
      }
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
