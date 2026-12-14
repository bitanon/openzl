// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import 'core/converter.dart';
import 'core/format.dart';
import 'core/limits.dart';
import 'encoding/block.dart';
import 'encoding/header.dart';
import 'encoding/select.dart';
import 'graph.dart';

/// Converts byte lists to OpenZL version 28 frames with one serial input.
final class OpenZLEncoder extends ByteConverter {
  /// Creates an encoder with a fixed [graph] selection policy.
  const OpenZLEncoder({
    this.graph = OpenZLGraph.auto,
    this.checksum = true,
    this.recordWidth = 4,
    this.maxInputSize,
  }) : super(_checkLength);

  /// Bytes per record for [OpenZLGraph.transpose], from 1 to 1 MiB.
  /// The input must contain a whole number of records.
  final int recordWidth;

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
    final out = BytesBuilder(copy: false);
    out.add(writeHeader(src.length, checksum: checksum));
    var start = 0;
    do {
      final end = min(start + length, src.length);
      final block = Uint8List.sublistView(src, start, end);
      final plan = choosePlan(block, graph, recordWidth);
      out.add(writeBlock(block, plan, checksum: checksum));
      start = end;
    } while (start < src.length);
    out.addByte(0); // No more blocks.
    return out.takeBytes();
  }

  // The length of each block, after checking that the graph takes [length]
  // input bytes.
  int _blockLength(int length) {
    if (graph == OpenZLGraph.delta32 && length % 4 != 0) {
      throw ArgumentError('delta32 requires a multiple of four bytes');
    }
    if (graph != OpenZLGraph.transpose) {
      return blockSize;
    }
    if (recordWidth < 1 ||
        recordWidth > blockSize ||
        length % recordWidth != 0) {
      throw ArgumentError('Expected whole records of 1 to 1048576 bytes');
    }
    return blockSize - blockSize % recordWidth;
  }
}

void _checkLength(int length, int? limit) {
  if (exceedsLimit(length, limit)) {
    throw ArgumentError('Input exceeds limit');
  }
  if (length >= 0xffffffff) {
    throw ArgumentError('Input too large for a 32-bit size');
  }
}
