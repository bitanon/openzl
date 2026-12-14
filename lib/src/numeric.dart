// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

part of '../openzl.dart';

Uint8List _transposeBytes(Uint8List data, int width) {
  final out = Uint8List(data.length);
  var p = 0;
  for (var column = 0; column < width; column++) {
    for (var i = column; i < data.length; i += width) {
      out[p++] = data[i];
    }
  }
  return out;
}

// OpenZL bit streams run least significant bit first. Spill whole bytes
// before combining a wide value so no shift needs more than 32 bits on JS.
Uint8List _pack(List<int> values, int bits) {
  final out = Uint8List((values.length * bits + 7) ~/ 8);
  var p = 0, acc = 0, used = 0;
  for (var i = 0; i < values.length; i++) {
    var value = values[i];
    var left = bits;
    while (left > 24) {
      out[p++] = (acc | (value << used)) & 255;
      acc = (value & 255) >>> (8 - used);
      value >>>= 8;
      left -= 8;
    }
    acc |= value << used;
    used += left;
    while (used >= 8) {
      out[p++] = acc & 255;
      used -= 8;
      acc >>>= 8;
    }
  }
  if (used > 0) out[p] = acc;
  return out;
}

List<int> _packHeader(int count, int bits, int width) {
  final extra = ((8 - (count * bits & 7)) & 7) ~/ bits;
  return [((width.bitLength - 1) << 6) | (bits - 1), if (extra != 0) extra];
}

Uint8List _unpack(Uint8List src, Uint8List header, int width, int limit) {
  final bits = 1 + (header[0] & 63);
  final extra = header.length == 2 ? header[1] : 0;
  final count = src.length * 8 ~/ bits - extra;
  if (bits > width * 8 || count < 0 || (count * bits + 7) ~/ 8 != src.length) {
    throw const FormatException('Invalid packed length');
  }
  _checkSize(count * width, limit);
  final out = Uint8List(count * width);
  var pos = 0, available = 0, acc = 0;
  for (var i = 0; i < out.length; i += width) {
    var left = bits;
    var j = i;
    while (left > 0) {
      final take = left > 8 ? 8 : left;
      if (available < take) {
        acc |= src[pos++] << available;
        available += 8;
      }
      out[j++] = acc & ((1 << take) - 1);
      acc >>>= take;
      available -= take;
      left -= take;
    }
  }
  return out;
}

int _read(ByteData bytes, int pos, int width) => switch (width) {
  1 => bytes.getUint8(pos),
  2 => bytes.getUint16(pos, Endian.little),
  _ => bytes.getUint32(pos, Endian.little),
};

void _put(ByteData bytes, int pos, int width, int x) {
  switch (width) {
    case 1:
      bytes.setUint8(pos, x & 255);
    case 2:
      bytes.setUint16(pos, x & 65535, Endian.little);
    default:
      bytes.setUint32(pos, x & 0xffffffff, Endian.little);
  }
}

_Plan? _differences(
  Uint8List input,
  int width, {
  bool force = false,
  int budget = 0,
}) {
  final count = input.length ~/ width - 1;
  final bytes = ByteData.sublistView(input);
  final mask = 0xffffffff >>> (32 - width * 8);
  final sign = 1 << (width * 8 - 1);
  var prev = _read(bytes, 0, width);
  var combined = 0;
  var step = 0;
  // Reject high-entropy candidates before allocating a full delta buffer.
  final sample = count < 32 ? count : 32;
  for (var i = 1; !force && i <= sample; i++) {
    final value = _read(bytes, i * width, width);
    final d = (value - prev) & mask;
    if (d >= (sign >>> 1) && d < sign + (sign >>> 1)) return null;
    if (i == 1) step = d;
    if (step != d && count > budget * 8) return null;
    prev = value;
  }
  prev = _read(bytes, 0, width);
  final first = input.sublist(0, width);
  if (!force) {
    // A constant stride needs only the first value and a single delta.
    var i = 1;
    for (; i <= count; i++) {
      if (_read(bytes, i * width, width) != (prev + step * i) & mask) break;
    }
    // Packing the deltas takes at least one bit each, even a zero stride's.
    final firstZ = (step & sign) == 0 ? step * 2 : (mask - step) * 2 + 1;
    final strideBits = firstZ == 0 ? 1 : firstZ.bitLength;
    if (i > count && count * strideBits > 8 * (width + 4)) {
      final stride = Uint8List(width);
      _put(ByteData.sublistView(stride), 0, width, step);
      return _Plan(stride, [
        (_fromStruct, [width]),
        (_constantFixed, _varint(count)),
        (_numToStruct, const []),
        (_delta, first),
        (_toNum, const []),
      ]);
    }
    if (count > budget * 8) return null;
  }
  final values = Uint32List(count);
  for (var i = 0; i < count; i++) {
    final value = _read(bytes, (i + 1) * width, width);
    final d = (value - prev) & mask;
    final z = (d & sign) == 0 ? d * 2 : (mask - d) * 2 + 1;
    values[i] = z;
    combined |= z;
    prev = value;
  }
  final bits = combined == 0 ? 1 : combined.bitLength;
  if (!force && (bits >= width * 8 || bits * count > budget * 8)) return null;
  return _Plan(_pack(values, bits), [
    (_packInts, _packHeader(count, bits, width)),
    (_zigzag, const []),
    (_delta, first),
    (_toNum, const []),
  ]);
}

Uint8List _undoNumeric(
  Uint8List data,
  int width,
  Uint8List header,
  bool delta,
) {
  final out = Uint8List(data.length + header.length);
  final src = ByteData.sublistView(data);
  final dst = ByteData.sublistView(out);
  var prev = 0;
  if (header.isNotEmpty) {
    out.setAll(0, header);
    prev = _read(dst, 0, width);
  }
  for (var i = 0; i < data.length; i += width) {
    final v = _read(src, i, width);
    prev = delta ? (prev + v) & 0xffffffff : (v >>> 1) ^ -(v & 1);
    _put(dst, i + header.length, width, prev);
  }
  return out;
}
