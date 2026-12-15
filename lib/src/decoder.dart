// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'core/converter.dart';
import 'core/limits.dart';
import 'core/reader.dart';
import 'decoding/block.dart';
import 'decoding/header.dart';

/// Reads a single known-size, serial OpenZL frame (versions 8 through 28).
///
/// Only linear graphs of supported standard transforms are accepted.
/// Invalid or unsupported frames throw [FormatException]. Checksums are
/// verified whenever present, regardless of the encoding configuration.
/// Each transform that writes bytes counts them plus 4 KiB, and the
/// transforms of a frame may count at most eight times its output size plus
/// 64 KiB, which keeps decoding time in proportion to the output.
///
/// {@category Codec and streams}
/// {@category Untrusted frames}
final class OpenZLDecoder extends ByteConverter {
  /// Creates a decoder with inclusive output and input limits in bytes.
  const OpenZLDecoder({this.maxOutputSize = 256 << 20, this.maxInputSize})
      : super(_checkLength);

  /// Maximum decoded size. Also bounds transform expansion within a block.
  final int maxOutputSize;

  /// Maximum frame size in bytes, or null for no limit. A larger frame
  /// throws [FormatException]. A chunked conversion throws on the chunk
  /// that passes the limit, before buffering it.
  @override
  final int? maxInputSize;

  @override
  Uint8List convert(List<int> input) {
    if (maxOutputSize < 0) {
      throw ArgumentError('Negative output limit');
    }
    _checkLength(input.length, maxInputSize);
    final r = ByteReader(toBytes(input));
    final frame = readHeader(r, maxOutputSize);
    final budget = WorkBudget(frame.size);
    final out = BytesBuilder(copy: false);
    var blocks = 0;
    var remaining = frame.size;
    do {
      final block = readBlock(r, frame, remaining, budget);
      if (block == null) {
        break;
      }
      out.add(block);
      blocks++;
      remaining -= block.length;
    } while (frame.version >= 21);
    if (r.pos != r.data.length) {
      throw const FormatException('Trailing bytes');
    }
    if (remaining != 0) {
      throw const FormatException('Incorrect output size');
    }
    if (blocks == 0) {
      throw const FormatException('Missing OpenZL block');
    }
    return out.takeBytes();
  }
}

void _checkLength(int length, int? limit) {
  if (exceedsLimit(length, limit)) {
    throw const FormatException('OpenZL input exceeds limit');
  }
}
