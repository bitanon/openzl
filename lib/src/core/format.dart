// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// See src/openzl/common/wire_format.h in meta/openzl.

/// A frame starts with this number plus its version, as a little-endian
/// 32-bit integer.
const magic = 0xd7b1a5c0;

/// The frame version the encoder writes, and the newest the decoder reads.
const formatVersion = 28;

/// The largest block the encoder writes, in bytes.
const blockSize = 1 << 20;

/// Bytes needed for [count] consecutive fields of [bits] bits each.
int packedSize(int count, int bits) => (count * bits + 7) ~/ 8;

/// Standard OpenZL transform IDs, named for what they do when encoding.
abstract final class TransformId {
  /// Replaces each integer with its difference from the previous one.
  static const delta = 1;

  /// Groups the bytes of fixed-width records by position.
  static const transpose = 2;

  /// Maps signed integers to unsigned ones: 0, -1, 1, -2 to 0, 1, 2, 3.
  static const zigzag = 3;

  /// Converts serial bytes to fixed-width records.
  static const toStruct = 5;

  /// Converts fixed-width records to serial bytes; its header is the width.
  static const fromStruct = 6;

  /// Converts fixed-width records to integers.
  static const structToNum = 7;

  /// Converts integers to fixed-width records.
  static const numToStruct = 8;

  /// Converts serial bytes to little-endian integers.
  static const toNum = 9;

  /// Converts integers to serial bytes; its header is log2 of the width.
  static const fromNum = 10;

  /// Compresses serial bytes with Zstandard.
  static const zstd = 22;

  /// Compresses fixed-width records with Zstandard, up to version 10.
  static const zstdFixed = 23;

  /// Packs bytes in fewer bits.
  static const packBytes = 27;

  /// Packs integers in fewer bits.
  static const packInts = 28;

  /// Stores a run of one byte once; its header is the count.
  static const constant = 44;

  /// Stores a run of one fixed-width record once; its header is the count.
  static const constantFixed = 45;

  /// Compresses serial bytes with LZ4; its header is the original size.
  static const lz4 = 62;
}
