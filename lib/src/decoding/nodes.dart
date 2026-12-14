// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/reader.dart';

/// One transform of a block and its private header.
typedef Node = (int id, Uint8List header);

/// Reads a block's transform table, private headers and stored stream.
/// The stream length separates the header sizes from the headers themselves.
///
/// Only a linear chain of standard transforms is supported: the flags for
/// custom IDs, variable outputs and multiple inputs must be zero, and every
/// stream distance one, which is written as zero.
(List<Node>, Uint8List) readPayload(ByteReader r, int count, int version) {
  if (count == 0) {
    return (const <Node>[], r.take(r.varint()));
  }
  final bytes = packedSize(count, 1);
  r.zeros(bytes); // Custom IDs.
  final bits = version >= 24 ? 7 : 6;
  final packed = r.take(packedSize(count, bits));
  final flags = r.take(bytes);
  final sizes = List<int>.filled(count, 0);
  for (var i = 0; i < count; i++) {
    if (flags[i ~/ 8] & (1 << (i & 7)) != 0) {
      sizes[i] = r.varint() + 1;
    }
  }
  r.zeros(bytes); // Variable outputs.
  if (version >= 16) {
    r.zeros(bytes); // Multiple inputs.
  }
  r.zeros(packedSize(count, count.bitLength)); // All distances are one.
  final length = r.varint();
  final nodes = [
    for (var i = 0; i < count; i++)
      (_readId(packed, i * bits, bits), r.take(sizes[i])),
  ];
  return (nodes, r.take(length));
}

// A six- or seven-bit ID spans at most two bytes.
int _readId(Uint8List packed, int pos, int bits) {
  final j = pos ~/ 8;
  final word = packed[j] | (j + 1 < packed.length ? packed[j + 1] << 8 : 0);
  return (word >>> (pos & 7)) & ((1 << bits) - 1);
}
