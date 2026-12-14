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
/// Chunked conversions buffer all input, up to [maxInputSize], until the
/// sink is closed.
final class OpenZLCodec extends Codec<List<int>, List<int>> {
  /// Builds a codec. [graph], [recordWidth] and [checksum] apply to
  /// encoding, [maxOutputSize] to decoding and [maxInputSize] to both.
  const OpenZLCodec({
    this.graph = OpenZLGraph.auto,
    this.recordWidth = 4,
    this.checksum = true,
    this.maxOutputSize = 256 << 20,
    this.maxInputSize,
  });

  /// The graph to use for encoding.
  final OpenZLGraph graph;

  /// Bytes per record for [OpenZLGraph.transpose]. Defaults to four.
  final int recordWidth;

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

abstract base class _Converter extends Converter<List<int>, List<int>> {
  const _Converter();

  int? get maxInputSize;

  /// Throws if [length] bytes of input are more than this converter takes.
  void _checkInput(int length);

  bool _exceeds(int length) {
    final limit = maxInputSize;
    if (limit == null) return false;
    if (limit < 0) throw ArgumentError('Negative input limit');
    return length > limit;
  }

  @override
  ByteConversionSink startChunkedConversion(Sink<List<int>> sink) =>
      _InputSink(this, sink);
}

// Collects a chunked conversion's input and converts it on close. Each
// chunk is checked as it arrives: its values must be bytes, and the total
// must fit the converter's input limit. After a failed chunk the sink drops
// its input and closes without output.
final class _InputSink extends ByteConversionSink {
  _InputSink(this._converter, this._sink);

  final _Converter _converter;
  final Sink<List<int>> _sink;
  BytesBuilder? _input = BytesBuilder();
  var _length = 0;
  var _closed = false;

  @override
  void add(List<int> chunk) => addSlice(chunk, 0, chunk.length, false);

  @override
  void addSlice(List<int> chunk, int start, int end, bool isLast) {
    RangeError.checkValidRange(start, end, chunk.length);
    try {
      final input = _input;
      if (input == null) return;
      _input = null;
      _converter._checkInput(_length + end - start);
      if (chunk is! Uint8List) {
        for (var i = start; i < end; i++) {
          final value = chunk[i];
          if (value < 0 || value > 255) {
            throw _notByte(value, _length + i - start);
          }
        }
      }
      input.add(
        start == 0 && end == chunk.length ? chunk : chunk.sublist(start, end),
      );
      _length += end - start;
      _input = input;
    } finally {
      if (isLast) close();
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    final input = _input;
    _input = null;
    if (input != null) _sink.add(_converter.convert(input.takeBytes()));
    _sink.close();
  }
}

Uint8List _bytes(List<int> input) {
  if (input is Uint8List) return input;
  final bytes = Uint8List(input.length);
  for (var i = 0; i < bytes.length; i++) {
    final value = input[i];
    if (value < 0 || value > 255) throw _notByte(value, i);
    bytes[i] = value;
  }
  return bytes;
}

ArgumentError _notByte(int value, int index) =>
    ArgumentError.value(value, 'input[$index]', 'Expected a byte');
