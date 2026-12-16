// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// A compression graph for each block of an OpenZL frame.
///
/// {@category Graphs}
enum OpenZLGraph {
  /// Choose among stored, constant, bit-packed, delta, LZ4 and Zstandard
  /// blocks, keeping the smallest.
  auto,

  /// Store bytes verbatim.
  store,

  /// Pack bytes using the minimum bit width that fits the largest value.
  bitpack,

  /// Encode little-endian 32-bit integers as ZigZag-packed differences.
  /// The input length must be a multiple of four.
  delta32,

  /// Group corresponding bytes of fixed-width records, then use [auto].
  transpose,

  /// Compress each block using the standard OpenZL LZ4 transform.
  lz4,

  /// Compress each block using the standard OpenZL Zstandard transform.
  zstd,
}
