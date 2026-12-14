// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// OpenZL compression for a single serial input.
///
/// See [OpenZLGraph] for encoding strategies and [OpenZLDecoder] for limits.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:zstd_neo/zstd_neo.dart' show ZstdCodec, ZstdException;

import 'src/checksum.dart' show hash32;

part 'src/decoder.dart';
part 'src/encoder.dart';
part 'src/lz4.dart';
part 'src/numeric.dart';
part 'src/wire.dart';

/// The default codec, with automatic graph selection and both checksums.
const openzl = OpenZLCodec();

/// A compression graph for each block of an OpenZL frame.
enum OpenZLGraph {
  /// Choose among stored, constant, bit-packed, delta and LZ4 blocks.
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

/// A byte codec for one complete OpenZL frame per conversion.
///
/// Both directions accept byte lists. A [Uint8List] avoids an input copy.
/// Chunked conversions buffer all input until the sink is closed.
final class OpenZLCodec extends Codec<List<int>, List<int>> {
  /// Builds a codec. [graph] and [checksum] apply only to encoding.
  const OpenZLCodec({
    this.graph = OpenZLGraph.auto,
    this.recordWidth = 4,
    this.checksum = true,
    this.maxOutputSize = 256 << 20,
  });

  /// The graph to use for encoding.
  final OpenZLGraph graph;

  /// Bytes per record for [OpenZLGraph.transpose]. Defaults to four.
  final int recordWidth;

  /// Write XXH3 checksums for the header, compressed blocks and content.
  final bool checksum;

  /// Maximum decoded size in bytes. Defaults to 256 MiB.
  final int maxOutputSize;

  @override
  OpenZLEncoder get encoder =>
      OpenZLEncoder(graph: graph, checksum: checksum, recordWidth: recordWidth);

  @override
  OpenZLDecoder get decoder => OpenZLDecoder(maxOutputSize: maxOutputSize);

  @override
  Uint8List encode(List<int> input) => encoder.convert(input);

  @override
  Uint8List decode(List<int> encoded) => decoder.convert(encoded);
}

abstract base class _Converter extends Converter<List<int>, List<int>> {
  const _Converter();

  @override
  ByteConversionSink startChunkedConversion(Sink<List<int>> sink) =>
      ByteConversionSink.withCallback((bytes) {
        sink.add(convert(bytes));
        sink.close();
      });
}

Uint8List _bytes(List<int> input) {
  if (input is Uint8List) return input;
  final bytes = Uint8List(input.length);
  for (var i = 0; i < bytes.length; i++) {
    final value = input[i];
    if (value < 0 || value > 255) {
      throw ArgumentError.value(value, 'input[$i]', 'Expected a byte');
    }
    bytes[i] = value;
  }
  return bytes;
}
