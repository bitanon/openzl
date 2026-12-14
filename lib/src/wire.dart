// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

part of '../openzl.dart';

// See src/openzl/common/wire_format.h in meta/openzl.
const _magic = 0xd7b1a5c0;
const _version = 28;
const _blockSize = 1 << 20;
const _delta = 1, _transpose = 2, _zigzag = 3, _toStruct = 5, _fromStruct = 6;
const _structToNum = 7, _numToStruct = 8, _toNum = 9, _fromNum = 10;
const _zstd = 22, _zstdFixed = 23, _packBytes = 27, _packInts = 28;
const _constant = 44, _constantFixed = 45, _lz4 = 62;

void _write32(List<int> out, int value) {
  out.add(value & 255);
  out.add((value >>> 8) & 255);
  out.add((value >>> 16) & 255);
  out.add((value >>> 24) & 255);
}

void _writeVarint(List<int> out, int n) {
  while (n >= 128) {
    out.add(128 | (n & 127));
    n >>>= 7;
  }
  out.add(n);
}

List<int> _varint(int n) {
  final bytes = <int>[];
  _writeVarint(bytes, n);
  return bytes;
}

final class _Reader {
  _Reader(this.data);
  final Uint8List data;
  int pos = 0;

  int byte() {
    if (pos == data.length) {
      throw const FormatException('Truncated OpenZL frame');
    }
    return data[pos++];
  }

  Uint8List take(int size) {
    final start = pos;
    if (size > data.length - start) {
      throw const FormatException('Truncated OpenZL frame');
    }
    pos += size;
    return Uint8List.sublistView(data, start, pos);
  }

  int read32() {
    final p = pos;
    if (data.length - p < 4) {
      throw const FormatException('Truncated OpenZL frame');
    }
    pos = p + 4;
    return data[p] |
        (data[p + 1] << 8) |
        (data[p + 2] << 16) |
        (data[p + 3] << 24);
  }

  int varint() {
    var value = 0;
    for (var shift = 0; ; shift += 7) {
      final b = byte();
      if (shift == 28 && b > 15) {
        throw const FormatException('Oversized varint');
      }
      value |= (b & 127) << shift;
      if (b < 128) return value;
    }
  }

  void zeros(int count) {
    for (var i = 0; i < count; i++) {
      if (byte() != 0) throw const FormatException('Unsupported OpenZL graph');
    }
  }
}

int _headerValue(Uint8List header) {
  final r = _Reader(header);
  final value = r.varint();
  if (value == 0 || r.pos != header.length) {
    throw const FormatException('Invalid transform parameter');
  }
  return value;
}

void _checkSize(int size, int limit) {
  if (size > limit) throw const FormatException('OpenZL output exceeds limit');
}
