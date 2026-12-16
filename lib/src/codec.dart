// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:typed_data';

import 'decoder.dart';
import 'encoder.dart';
import 'graph.dart';

/// The default codec, with automatic graph selection and both checksums.
///
/// {@category Codec and streams}
const openzl = OpenZLCodec();

/// A byte codec for one complete OpenZL frame per conversion.
///
/// Both directions accept byte lists. A [Uint8List] avoids an input copy.
/// Chunked conversions buffer all input, up to [maxInputSize], until the
/// sink is closed.
///
/// {@category Codec and streams}
final class OpenZLCodec extends Codec<List<int>, List<int>> {
  /// Builds a codec. [graph], [recordWidth], [fields], [level] and
  /// [checksum] apply to encoding, [maxOutputSize] to decoding and
  /// [maxInputSize] to both.
  const OpenZLCodec({
    this.graph = OpenZLGraph.auto,
    this.recordWidth = 4,
    this.fields = const [4],
    this.level = 3,
    this.checksum = true,
    this.maxOutputSize = 256 << 20,
    this.maxInputSize,
  });

  /// The graph to use for encoding.
  final OpenZLGraph graph;

  /// Bytes per record for [OpenZLGraph.transpose]. Defaults to four.
  final int recordWidth;

  /// Bytes per field of each record for [OpenZLGraph.fields]. Defaults to
  /// one field of four bytes. See [OpenZLEncoder.fields].
  final List<int> fields;

  /// The Zstandard compression level, from 1 to 22. Defaults to 3. See
  /// [OpenZLEncoder.level].
  final int level;

  /// Write XXH3 checksums for the header, compressed blocks and content.
  final bool checksum;

  /// Maximum decoded size in bytes. Defaults to 256 MiB.
  final int maxOutputSize;

  /// Maximum input size in bytes for each conversion, data to encode or a
  /// frame to decode, or null for no limit. Set it when a stream adapter
  /// reads untrusted input.
  final int? maxInputSize;

  @override
  OpenZLEncoder get encoder => OpenZLEncoder(
        graph: graph,
        checksum: checksum,
        recordWidth: recordWidth,
        fields: fields,
        level: level,
        maxInputSize: maxInputSize,
      );

  @override
  OpenZLDecoder get decoder => OpenZLDecoder(
        maxOutputSize: maxOutputSize,
        maxInputSize: maxInputSize,
      );

  @override
  Uint8List encode(List<int> input) => encoder.convert(input);

  @override
  Uint8List decode(List<int> encoded) => decoder.convert(encoded);
}
