// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Appends [value] as a little-endian 32-bit integer.
void write32(List<int> out, int value) {
  out.add(value & 255);
  out.add((value >>> 8) & 255);
  out.add((value >>> 16) & 255);
  out.add((value >>> 24) & 255);
}

/// Appends [n] as an unsigned varint, seven bits per byte.
void writeVarint(List<int> out, int n) {
  while (n >= 128) {
    out.add(128 | (n & 127));
    n >>>= 7;
  }
  out.add(n);
}

/// Returns [n] as an unsigned varint, seven bits per byte.
List<int> varint(int n) {
  final bytes = <int>[];
  writeVarint(bytes, n);
  return bytes;
}
