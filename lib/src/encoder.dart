// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import 'core/converter.dart';
import 'core/format.dart';
import 'core/limits.dart';
import 'core/parallel.dart'
    if (dart.library.js_interop) 'core/parallel_web.dart';
import 'encoding/block.dart';
import 'encoding/header.dart';
import 'encoding/select.dart';
import 'graph.dart';

/// Converts byte lists to OpenZL version 28 frames with one serial input.
///
/// {@category Codec and streams}
/// {@category Graphs}
final class OpenZLEncoder extends ByteConverter {
  /// Creates an encoder with a fixed [graph] selection policy.
  const OpenZLEncoder({
    this.graph = OpenZLGraph.auto,
    this.checksum = true,
    this.recordWidth = 4,
    this.fields = const [4],
    this.level = 3,
    this.maxInputSize,
  }) : super(_checkLength);

  /// Bytes per record for [OpenZLGraph.transpose], from 1 to 1 MiB.
  /// The input must contain a whole number of records.
  final int recordWidth;

  /// Bytes per field of each record, in record order, for
  /// [OpenZLGraph.fields]: 1 to 63 fields of 1 byte or more, in records of
  /// at most 1 MiB. Defaults to one field of four bytes. The input must
  /// contain a whole number of records.
  final List<int> fields;

  /// The Zstandard compression level, from 1 to 22, for
  /// [OpenZLGraph.zstd] and the Zstandard candidates of [OpenZLGraph.auto]
  /// and [OpenZLGraph.transpose]. Higher levels write smaller frames,
  /// encode more slowly and decode at about the same speed. Defaults to 3.
  final int level;

  /// Compression strategy, evaluated independently for each 1 MiB block.
  final OpenZLGraph graph;

  /// Whether to include header, compressed and uncompressed checksums.
  final bool checksum;

  /// Maximum input size in bytes, or null for no limit below 4 GiB. Larger
  /// input throws [ArgumentError]. A chunked conversion throws on the chunk
  /// that passes the limit, before buffering it.
  @override
  final int? maxInputSize;

  @override
  Uint8List convert(List<int> input) {
    _checkLength(input.length, maxInputSize);
    final length = _blockLength(input.length);
    final src = toBytes(input);
    final header = writeHeader(src.length, checksum: checksum);
    if (src.length <= length) {
      return _encodeBlock(src, header);
    }
    final out = BytesBuilder(copy: false)..add(header);
    for (var start = 0; start < src.length; start += length) {
      final block = Uint8List.sublistView(
        src,
        start,
        min(start + length, src.length),
      );
      out.add(_encodeBlock(block));
    }
    out.addByte(0); // No more blocks.
    return out.takeBytes();
  }

  Uint8List _encodeBlock(Uint8List block, [List<int> header = const []]) {
    final plan = choosePlan(block, graph, recordWidth, level, fields);
    return writeBlock(block, plan, checksum: checksum, frameHeader: header);
  }

  // The length of each block, after checking that the graph takes [length]
  // input bytes.
  int _blockLength(int length) {
    if (level < 1 || level > 22) {
      throw ArgumentError('Expected a level of 1 to 22');
    }
    if (graph == OpenZLGraph.delta32 && length % 4 != 0) {
      throw ArgumentError('delta32 requires a multiple of four bytes');
    }
    var width = recordWidth;
    if (graph == OpenZLGraph.fields) {
      if (fields.isEmpty ||
          fields.length > maxFields ||
          fields.any((field) => field < 1 || field > blockSize)) {
        throw ArgumentError('Expected 1 to 63 fields of 1 byte or more');
      }
      width = fields.fold(0, (sum, field) => sum + field);
    } else if (graph != OpenZLGraph.transpose) {
      return blockSize;
    }
    if (width < 1 || width > blockSize || length % width != 0) {
      throw ArgumentError('Expected whole records of 1 to 1048576 bytes');
    }
    return blockSize - blockSize % width;
  }
}

/// Encodes [input] to the frame [encoder] would write, its blocks spread
/// over at most [isolates] isolates.
Future<Uint8List> encodeParallel(
  OpenZLEncoder encoder,
  List<int> input,
  int isolates,
) async {
  if (isolates < 1) {
    throw ArgumentError('Expected 1 isolate or more');
  }
  _checkLength(input.length, encoder.maxInputSize);
  final length = encoder._blockLength(input.length);
  final src = toBytes(input);
  final out = BytesBuilder(copy: false)
    ..add(writeHeader(src.length, checksum: encoder.checksum));
  final blocks =
      await convertBlocks(src, length, isolates, encoder._encodeBlock);
  blocks.forEach(out.add);
  out.addByte(0); // No more blocks.
  return out.takeBytes();
}

void _checkLength(int length, int? limit) {
  if (exceedsLimit(length, limit)) {
    throw ArgumentError('Input exceeds limit');
  }
  if (length >= 0xffffffff) {
    throw ArgumentError('Input too large for a 32-bit size');
  }
}
