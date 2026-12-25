// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'encoder.dart' show OpenZLEncoder;

/// A compression graph for each block of an OpenZL frame.
///
/// {@category Graphs}
enum OpenZLGraph {
  /// Choose among stored, constant, bit-packed, delta, LZ4 and Zstandard
  /// blocks, keeping the smallest. Records of up to 64 bytes that a block
  /// seems to hold are split into fields, as [fields] splits them.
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

  /// Split fixed-width records into the fields that
  /// [OpenZLEncoder.fields] gives, then use [auto] on each field.
  fields,

  /// Compress each block using the standard OpenZL LZ4 transform.
  lz4,

  /// Compress each block using the standard OpenZL Zstandard transform.
  zstd,
}
