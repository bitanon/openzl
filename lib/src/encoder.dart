// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

part of '../openzl.dart';

/// Converts byte lists to OpenZL version 28 frames with one serial input.
final class OpenZLEncoder extends _Converter {
  /// Creates an encoder with a fixed [graph] selection policy.
  const OpenZLEncoder({
    this.graph = OpenZLGraph.auto,
    this.checksum = true,
    this.recordWidth = 4,
    this.maxInputSize,
  });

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
  void _checkInput(int length) {
    if (_exceeds(length)) throw ArgumentError('Input exceeds limit');
    if (length >= 0xffffffff) {
      throw ArgumentError('Input too large for a 32-bit size');
    }
  }

  @override
  Uint8List convert(List<int> input) {
    _checkInput(input.length);
    if (graph == OpenZLGraph.delta32 && input.length % 4 != 0) {
      throw ArgumentError('delta32 requires a multiple of four bytes');
    }
    var blockSize = _blockSize;
    if (graph == OpenZLGraph.transpose) {
      if (recordWidth < 1 ||
          recordWidth > blockSize ||
          input.length % recordWidth != 0) {
        throw ArgumentError('Expected whole records of 1 to 1048576 bytes');
      }
      blockSize -= blockSize % recordWidth;
    }
    final src = _bytes(input);
    final header = <int>[];
    _write32(header, _magic + _version);
    header.addAll([checksum ? 3 : 0, 1]);
    _writeVarint(header, src.length + 1);
    if (checksum) header.add(hash32(Uint8List.fromList(header)) & 255);
    final out = BytesBuilder(copy: false);
    var start = 0;
    do {
      final end = start + blockSize;
      final block = start == 0 && src.length <= blockSize
          ? src
          : Uint8List.sublistView(
              src,
              start,
              end < src.length ? end : src.length,
            );
      final plan = graph == OpenZLGraph.transpose && block.isNotEmpty
          ? _records(block, recordWidth)
          : _choose(block, graph);
      final prefix = plan.prefix;
      // Reserve the frame header and terminator in the boundary blocks.
      // A single block can go straight to the caller without a second copy.
      final offset = start == 0 ? header.length : 0;
      final footer = offset + prefix.length + plan.data.length;
      final chunk = Uint8List(
        footer + (checksum ? 8 : 0) + (end >= src.length ? 1 : 0),
      );
      if (start == 0) chunk.setAll(0, header);
      chunk.setAll(offset, prefix);
      chunk.setAll(offset + prefix.length, plan.data);
      if (checksum) {
        final words = ByteData.sublistView(chunk);
        words.setUint32(footer, hash32(block), Endian.little);
        words.setUint32(
          footer + 4,
          hash32(Uint8List.sublistView(chunk, offset, footer + 4)),
          Endian.little,
        );
      }
      if (src.length <= blockSize) return chunk;
      out.add(chunk);
      start = end;
    } while (start < src.length);
    return out.takeBytes();
  }
}

_Plan _records(Uint8List block, int width) {
  final columns = _transposeBytes(block, width);
  final next = _choose(columns, OpenZLGraph.auto);
  return _Plan(next.data, [
    ...next.nodes,
    (_fromStruct, _varint(block.length ~/ width)),
    (_transpose, const []),
    (_toStruct, const []),
  ]);
}

// Standard, linear graph in decoder order. All nodes consume one stream
// and emit one, so each regenerated stream has distance one (encoded zero).
final class _Plan {
  _Plan(this.data, [this.nodes = const []]);
  final Uint8List data;
  final List<(int, List<int>)> nodes;
  late final List<int> prefix = _prefix();
  int get size => prefix.length + data.length;

  List<int> _prefix() {
    final n = nodes.length;
    final out = [n + 1, 1];
    if (n > 0) {
      out.add(0); // No custom IDs.
      out.addAll(_pack([for (final node in nodes) node.$1], 7));
      var flags = 0;
      for (var i = 0; i < n; i++) {
        if (nodes[i].$2.isNotEmpty) flags |= 1 << i;
      }
      out.add(flags);
      for (final (_, header) in nodes) {
        if (header.isNotEmpty) _writeVarint(out, header.length - 1);
      }
      out.addAll([0, 0]); // No variable outputs or multi-input nodes.
      out.addAll(List<int>.filled((n * n.bitLength + 7) ~/ 8, 0));
    }
    _writeVarint(out, data.length);
    for (final (_, header) in nodes) {
      out.addAll(header);
    }
    return out;
  }
}

_Plan _choose(Uint8List src, OpenZLGraph graph) {
  final n = src.length;
  if (n == 0 || graph == OpenZLGraph.store) return _Plan(src);
  if (graph == OpenZLGraph.delta32) return _differences(src, 4, force: true)!;
  if (graph == OpenZLGraph.zstd) {
    // The width replaces the Zstandard magic number in OpenZL v9+.
    final frame = const ZstdCodec().compress(src);
    frame[3] = 1;
    return _Plan(Uint8List.sublistView(frame, 3), [(_zstd, const [])]);
  }
  if (graph == OpenZLGraph.lz4) {
    return _Plan(_compressLz4(src), [(_lz4, _varint(n))]);
  }

  var best = _Plan(src);
  if (graph == OpenZLGraph.auto && n <= 8) return best;
  var union = 0, same = true;
  for (var i = 0; i < n; i++) {
    final b = src[i];
    union |= b;
    if (b != src[0]) same = false;
    if (!same && union >= 128) break;
  }
  if (same && graph == OpenZLGraph.auto) {
    final constant = _Plan(src.sublist(0, 1), [(_constant, _varint(n))]);
    return constant.size < best.size ? constant : best;
  }
  // Bound the other candidates by the cheapest known block. Repeated
  // patterns can make this substantially smaller than even one bit/byte.
  final lz = graph == OpenZLGraph.auto && best.size > 20
      ? _Plan(_compressLz4(src), [(_lz4, _varint(n))])
      : null;
  final budget = lz != null && lz.size < best.size ? lz.size : best.size;
  final bits = union == 0 ? 1 : union.bitLength;
  if ((bits < 8 && n * bits <= budget * 8) || graph == OpenZLGraph.bitpack) {
    final packed = _Plan(_pack(src, bits), [
      (_packBytes, _packHeader(n, bits, 1)),
    ]);
    if (graph == OpenZLGraph.bitpack) return packed;
    if (packed.size < best.size) best = packed;
  }
  if (n >= 32) {
    for (final width in const [4, 2, 1]) {
      if (n % width != 0) continue;
      final plan = _differences(src, width, budget: budget);
      if (plan != null && plan.size < best.size) best = plan;
    }
  }
  if (lz != null && lz.size < best.size) best = lz;
  return best;
}
