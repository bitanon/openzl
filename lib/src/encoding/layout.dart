// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show ln2, log, min;
import 'dart:typed_data';

import '../algorithms/delta.dart';
import '../algorithms/delta64.dart';
import '../algorithms/repeats.dart';
import '../algorithms/tokenize.dart';

/// The widest record that is looked for.
const maxRecord = 64;

// The windows spread over a block, and the bytes of each: the first
// [maxRecord] only precede the bytes that are compared.
const _windows = 8, _windowSize = 512;

// The fewest and most records that judge the fields.
const _fewest = 256, _most = 1024;

/// The width of the records that the block [src] seems to hold, up to
/// [maxRecord] bytes, or 0. Bytes repeat at the width of the records more
/// often than at most distances. Records of 1, 2, 4 and 8 bytes give 0:
/// the plans for integers take those.
int recordWidth(Uint8List src) {
  final bytes = ByteData.sublistView(src);
  final matches = Uint32List(maxRecord + 1);
  void count(int window) {
    final start = (src.length - _windowSize) * window ~/ (_windows - 1);
    for (var lag = 1; lag <= maxRecord; lag++) {
      matches[lag] +=
          repeats(bytes, start + maxRecord, start + _windowSize, lag);
    }
  }

  // Two windows dismiss most blocks that hold no records.
  count(2);
  count(5);
  if (_likelyWidth(matches, 2) == 0) {
    return 0;
  }
  for (final window in const [0, 1, 3, 4, 6, 7]) {
    count(window);
  }
  final width = _likelyWidth(matches, _windows);
  return width == 1 || width == 2 || width == 4 || width == 8 ? 0 : width;
}

// The shortest distance at which nearly as many bytes repeat as at any, by
// the [matches] at each in [windows] windows; or 0 if no distance stands
// out from the median by a twelfth of the bytes.
int _likelyWidth(Uint32List matches, int windows) {
  final sorted = Uint32List.fromList(matches)..sort();
  final most = sorted[maxRecord], median = sorted[maxRecord >>> 1];
  if ((most - median) * 12 < windows * (_windowSize - maxRecord)) {
    return 0;
  }
  var width = 1;
  while (matches[width] * 16 < most * 15) {
    width++;
  }
  return width;
}

/// At most [size] bytes of the records of [width] bytes in [src]: all of
/// them, or runs from four places.
Uint8List sampleRecords(Uint8List src, int width, int size) {
  final count = src.length ~/ width, run = size ~/ (4 * width);
  if (count <= 4 * run) {
    return src;
  }
  final out = Uint8List(4 * run * width);
  for (var k = 0; k < 4; k++) {
    final from = (count - run) * k ~/ 3 * width;
    out.setRange(k * run * width, (k + 1) * run * width, src, from);
  }
  return out;
}

/// Whether three quarters of the records of [width] bytes in [src] repeat
/// an earlier one whole, judged by a hash of each. Of records whose hashes
/// share a slot of the table, only the last is known.
bool recordsRepeat(Uint8List src, int width) {
  final count = src.length ~/ width, words = width >>> 2;
  final data = ByteData.sublistView(src);
  final bits = min(16, count.bitLength + 4);
  final table = Uint32List(1 << bits);
  var fresh = 0;
  for (var p = 0; p < count * width; p += width) {
    // A 20-bit multiplier keeps the product exact on dart2js.
    var hash = 0;
    for (var k = 0; k < words; k++) {
      hash ^= data.getUint32(p + 4 * k, Endian.little);
      hash = (hash * 0x9e377) & 0xffffffff;
      hash ^= hash >>> 15;
    }
    for (var k = p + 4 * words; k < p + width; k++) {
      hash = ((hash ^ src[k]) * 0x9e377) & 0xffffffff;
      hash ^= hash >>> 15;
    }
    // Once more, so that every bit reaches the highest.
    final slot = ((hash * 0x9e377) & 0xffffffff) >>> (32 - bits);
    if (table[slot] != hash) {
      table[slot] = hash;
      if (++fresh * 4 > count) {
        return false;
      }
    }
  }
  return true;
}

/// The widths of the fields, 8, 4, 2 or 1 bytes each, that split the
/// records of [width] bytes in [src] best, judged on a sixteenth of them,
/// 256 to 1024 records. A field costs the entropy of its bytes, of the
/// bytes of its ZigZag deltas or of its values, whichever is least, and its
/// graph: `size` bytes in all. The differences of a field of one byte take
/// no ZigZag.
({List<int> widths, double size}) recordFields(Uint8List src, int width) {
  final rows = (src.length ~/ (16 * width)).clamp(_fewest, _most);
  final sample = sampleRecords(src, width, rows * width);
  final costs = _Costs(sample, width);
  // A field takes about 24 bytes of graph and headers.
  final graph = 24 * 8 * width / src.length;
  // Blocks cut records anywhere, but only at a multiple of the bytes that
  // both the width and a block share: fields keep that alignment.
  final unit = width.gcd(8);
  final best = Float64List(width + 1)..fillRange(1, width + 1, double.infinity);
  final last = Uint8List(width + 1);
  for (var at = 0; at < width; at++) {
    // The wider field stays when a narrower one costs the same.
    for (final w in const [8, 4, 2, 1]) {
      if (at + w <= width && at % min(w, unit) == 0) {
        final cost = best[at] + costs.field(at, w) + graph;
        if (cost < best[at + w]) {
          best[at + w] = cost;
          last[at + w] = w;
        }
      }
    }
  }
  final widths = <int>[];
  for (var end = width; end > 0; end -= last[end]) {
    widths.add(last[end]);
  }
  return (
    widths: widths.reversed.toList(),
    size: best[width] / 8 * (src.length ~/ width),
  );
}

// The bits a record takes for each field that a sample of records may hold.
final class _Costs {
  _Costs(this.sample, this.width) : rows = sample.length ~/ width {
    for (var k = 2; k <= rows; k++) {
      _kLogK[k] = k * log(k);
    }
    for (var c = 0; c < width; c++) {
      _bytes[c] = _entropy(sample, c, width, rows);
    }
  }

  final Uint8List sample;
  final int width, rows;

  late final _kLogK = Float64List(rows + 1);
  late final _bytes = Float64List(width);
  final _counts = Uint32List(256);

  // The bits of the field of [w] bytes at [at].
  double field(int at, int w) {
    var bits = 0.0;
    for (var c = at; c < at + w; c++) {
      bits += _bytes[c];
    }
    if (bits == 0) {
      return bits;
    }
    final values = Uint8List(rows * w);
    for (var k = 0; k < w; k++) {
      for (var i = k, p = at + k; i < values.length; i += w, p += width) {
        values[i] = sample[p];
      }
    }
    if (w == 1) {
      // Coded as differences only if that saves a sixteenth.
      final stepped = _entropy(byteDeltas(values), 0, 1, rows - 1);
      return stepped < bits - bits / 16 ? stepped : bits;
    }
    final deltas = w == 8
        ? zigzagDeltas64(values)
        : narrowWords(zigzagDeltas(values, w).$1, w);
    var stepped = 0.0;
    for (var c = 0; c < w && stepped < bits; c++) {
      stepped += _entropy(deltas, c, w, rows - 1);
    }
    bits = min(bits, stepped);
    // A walk through few values repeats them more often in a whole block
    // than in a sample, so up to half may be distinct.
    return min(bits, valueBits(values, w, rows >>> 1) ?? bits);
  }

  // The entropy in bits of the bytes at [at] of [count] records of [width]
  // bytes in [data], with Miller and Madow's correction for a sample: half
  // a nat for each value that occurs but the first.
  double _entropy(Uint8List data, int at, int width, int count) {
    final counts = _counts..fillRange(0, 256, 0);
    for (var i = 0, p = at; i < count; i++, p += width) {
      counts[data[p]]++;
    }
    var nats = count * log(count) - 0.5;
    for (var s = 0; s < 256; s++) {
      final k = counts[s];
      if (k != 0) {
        nats += 0.5 - _kLogK[k];
      }
    }
    return nats / ln2 / count;
  }
}
