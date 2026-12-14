// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

part of '../openzl.dart';

/// Reads a single known-size, serial OpenZL frame (versions 8 through 28).
///
/// Only linear graphs of supported standard transforms are accepted.
/// Invalid or unsupported frames throw [FormatException]. Checksums are
/// verified whenever present, regardless of the encoding configuration.
/// Each transform counts the bytes it writes plus 4 KiB, and the transforms
/// of a frame may count at most eight times its output size plus 64 KiB,
/// which keeps decoding time in proportion to the output.
final class OpenZLDecoder extends _Converter {
  /// Creates a decoder with inclusive output and input limits in bytes.
  const OpenZLDecoder({this.maxOutputSize = 256 << 20, this.maxInputSize});

  /// Maximum decoded size. Also bounds transform expansion within a block.
  final int maxOutputSize;

  /// Maximum frame size in bytes, or null for no limit. A larger frame
  /// throws [FormatException]. A chunked conversion throws on the chunk
  /// that passes the limit, before buffering it.
  @override
  final int? maxInputSize;

  @override
  void _checkInput(int length) {
    if (_exceeds(length)) {
      throw const FormatException('OpenZL input exceeds limit');
    }
  }

  @override
  Uint8List convert(List<int> input) {
    if (maxOutputSize < 0) throw ArgumentError('Negative output limit');
    _checkInput(input.length);
    final r = _Reader(_bytes(input));
    final version = r.read32() - _magic;
    if (version < 8 || version > _version) {
      throw const FormatException('Invalid OpenZL magic or version');
    }
    final modern = version >= 21;
    var flags = modern ? r.byte() : 0;
    if (flags > (version >= 22 ? 7 : 3)) {
      throw const FormatException('Unsupported frame flags');
    }
    if (version >= 14 && r.byte() != (modern ? 1 : 0)) {
      throw const FormatException('Expected a single serial input');
    }
    final size = modern ? r.varint() - 1 : r.read32();
    if (size < 0) throw const FormatException('Unknown output size');
    _checkSize(size, maxOutputSize);
    if (flags & 4 != 0) {
      final length = r.varint();
      if (length > 10000) throw const FormatException('Comment too long');
      r.take(length);
    }
    if (flags & 2 != 0 &&
        (hash32(Uint8List.sublistView(r.data, 0, r.pos)) & 255) != r.byte()) {
      throw const FormatException('Invalid header checksum');
    }

    // Do not reserve the declared size until a block has been validated.
    BytesBuilder? result;
    Uint8List? first;
    var remaining = size;
    var copyFirst = false;
    // Each transform may write up to the remaining output, a block may chain
    // 64 of them, and a frame may hold any number of blocks. Bound their
    // total work instead, counting the bytes each transform writes plus a
    // fixed cost. Real graphs write each byte a few times, the C library's
    // at most three and this encoder's four, in few large blocks.
    var work = size * 8 + _workAllowance;
    do {
      final start = modern ? r.pos : 0;
      final count = version == 8 ? r.byte() : r.varint();
      if (modern && count == 0) break;
      final n = modern ? count - 1 : count;
      final streams = version == 8 ? r.byte() : r.varint();
      if (!modern) flags = r.byte();
      if (streams != 1 || n > 64 || (!modern && flags > 3)) {
        throw const FormatException('Unsupported block layout');
      }
      final nodes = _nodes(r, n, version);
      final length = r.varint();
      final headers = n == 0
          ? const <Uint8List>[]
          : [for (final node in nodes) r.take(node.$2)];
      final payload = r.take(length);
      final content = flags & 1 == 0 ? null : r.read32();
      if (flags & 2 != 0) {
        final compressed = Uint8List.sublistView(r.data, start, r.pos);
        if (hash32(compressed) != r.read32()) {
          throw const FormatException('Invalid block checksum');
        }
      }
      final (block, left) = n == 0
          ? (payload, work)
          : _restore(payload, nodes, headers, version, remaining, work);
      work = left;
      _checkSize(block.length, remaining);
      if (content != null && content != hash32(block)) {
        throw const FormatException('Invalid content checksum');
      }
      remaining -= block.length;
      if (first == null) {
        first = block;
        copyFirst = identical(block, payload);
      } else if (block.isNotEmpty) {
        result ??= BytesBuilder(copy: false)..add(first);
        result.add(block);
      }
    } while (modern);
    if (r.pos != r.data.length) throw const FormatException('Trailing bytes');
    if (remaining != 0) {
      throw const FormatException('Incorrect output size');
    }
    // Stored blocks and metadata-only conversions view caller-owned data.
    if (result != null) return result.toBytes();
    if (first == null) throw const FormatException('Missing OpenZL block');
    return copyFirst ? Uint8List.fromList(first) : first;
  }
}

List<(int, int)> _nodes(_Reader r, int n, int version) {
  if (n == 0) return const [];
  final bytes = (n + 7) ~/ 8;
  r.zeros(bytes);
  final bits = version >= 24 ? 7 : 6;
  final packed = r.take((n * bits + 7) ~/ 8);
  final flags = r.take(bytes);
  final nodes = <(int, int)>[];
  for (var i = 0; i < n; i++) {
    final pos = i * bits;
    final j = pos ~/ 8;
    final word = packed[j] | (j + 1 < packed.length ? packed[j + 1] << 8 : 0);
    final id = (word >>> (pos & 7)) & ((1 << bits) - 1);
    final length = flags[i ~/ 8] & (1 << (i & 7)) == 0 ? 0 : r.varint() + 1;
    nodes.add((id, length));
  }
  r.zeros(bytes); // Variable outputs.
  if (version >= 16) r.zeros(bytes); // Multiple inputs.
  r.zeros((n * n.bitLength + 7) ~/ 8); // All distances are one.
  return nodes;
}

enum _Type { serial, numeric, structure }

// The work a transform costs beyond the bytes it writes: about the time a
// Zstandard call takes to start, and allowed 16 times in any frame.
const _transformCost = 4 << 10, _workAllowance = 64 << 10;

// Undoes a block's transforms, each writing at most [limit] bytes and all
// together at most [work]. Returns the block and the work left.
(Uint8List, int) _restore(
  Uint8List data,
  List<(int, int)> nodes,
  List<Uint8List> headers,
  int version,
  int limit,
  int work,
) {
  var width = 1;
  var type = _Type.serial;
  for (var i = 0; i < nodes.length; i++) {
    final id = nodes[i].$1;
    final h = headers[i];
    final input = data;
    final need = switch (id) {
      _zigzag || _delta || _toNum || _structToNum => _Type.numeric,
      _constantFixed ||
      _toStruct ||
      _numToStruct ||
      _transpose => _Type.structure,
      _ => _Type.serial,
    };
    if (type != need) throw const FormatException('Invalid transform input');
    if (h.isNotEmpty &&
        const [
          _toStruct,
          _transpose,
          _toNum,
          _structToNum,
          _numToStruct,
          _zigzag,
          _zstd,
          _zstdFixed,
        ].contains(id)) {
      throw const FormatException('Unexpected transform header');
    }
    switch (id) {
      case _constant:
      case _constantFixed:
        if (version < 11) {
          throw const FormatException('Constant requires version 11');
        }
        final count = _headerValue(h);
        if (data.length != width) {
          throw const FormatException('Invalid constant');
        }
        _checkSize(count * width, limit);
        final out = Uint8List(count * width);
        if (width == 1) {
          out.fillRange(0, count, data[0]);
        } else {
          out.setAll(0, data);
          for (var p = width; p < out.length; p *= 2) {
            out.setRange(p, p * 2 < out.length ? p * 2 : out.length, out);
          }
        }
        data = out;
      case _lz4:
        if (version < 23) {
          throw const FormatException('LZ4 requires version 23');
        }
        final size = _headerValue(h);
        _checkSize(size, limit);
        data = _decompressLz4(data, size);
      case _zstd:
      case _zstdFixed:
        if (id == _zstdFixed && version > 10) {
          throw const FormatException('Obsolete Zstandard transform');
        }
        final r = _Reader(data);
        width = r.varint();
        if (width == 0 || (id == _zstd && width != 1)) {
          throw const FormatException('Invalid Zstandard width');
        }
        if (id == _zstdFixed) type = _Type.structure;
        data = _decodeZstd(r, version, limit);
      case _packInts:
      case _packBytes:
        if (h.isEmpty || h.length > 2) {
          throw const FormatException('Invalid bitpack header');
        }
        width = 1 << (h[0] >>> 6);
        if (id == _packBytes && width != 1) {
          throw const FormatException('Invalid byte packing width');
        }
        if (id == _packInts) type = _Type.numeric;
        data = _unpack(data, h, width, limit);
      case _fromStruct:
        width = _headerValue(h);
        type = _Type.structure;
      case _transpose:
        _checkSize(data.length, limit);
        if (data.isNotEmpty) {
          data = _transposeBytes(data, width);
          width = data.length ~/ width;
        }
      case _fromNum:
        if (h.length != 1 || h[0] > 3) {
          throw const FormatException('Invalid numeric width');
        }
        width = 1 << h[0];
        type = _Type.numeric;
      case _toNum:
      case _toStruct:
        type = _Type.serial;
        width = 1;
      case _numToStruct:
        type = _Type.numeric;
      case _structToNum:
        type = _Type.structure;
      case _delta:
      case _zigzag:
        final expected =
            id == _delta && version >= 13 && (h.isNotEmpty || data.isNotEmpty)
            ? width
            : 0;
        if (width > 4 || h.length != expected) {
          throw const FormatException(
            'Unsupported numeric transform width or header',
          );
        }
        _checkSize(data.length + h.length, limit);
        data = _undoNumeric(data, width, h, id == _delta);
      default:
        throw FormatException('Unsupported OpenZL transform $id');
    }
    // Conversions relabel their input; every other transform writes anew.
    if (!identical(data, input)) {
      work -= data.length + _transformCost;
      if (work < 0) {
        throw const FormatException('OpenZL transforms exceed work limit');
      }
    }
    if (data.length % width != 0 ||
        (type == _Type.numeric && !const [1, 2, 4, 8].contains(width))) {
      throw const FormatException('Invalid element width');
    }
  }
  if (type != _Type.serial) {
    throw const FormatException('Expected serial output');
  }
  return (data, work);
}

Uint8List _decodeZstd(_Reader r, int version, int limit) {
  final start = r.pos;
  if (version == 8 && r.read32() != 0xfd2fb528) {
    throw const FormatException('Invalid Zstandard magic');
  }
  // Require an explicit content size, as the OpenZL decoder does. Validate
  // the block boundaries too, since a Zstd codec may accept multiple frames.
  final flags = r.byte();
  final single = flags & 32 != 0;
  if (!single) r.byte();
  if (flags & 3 != 0 || (!single && flags < 64)) {
    throw const FormatException('Unsupported Zstandard header');
  }
  final size = switch (flags >>> 6) {
    0 => r.byte(),
    1 => 256 + r.byte() + (r.byte() << 8),
    _ => r.read32(),
  };
  if (flags >= 192) r.zeros(4);
  _checkSize(size, limit);
  int block;
  do {
    block = r.byte() | (r.byte() << 8) | (r.byte() << 16);
    r.take((block & 6) == 2 ? 1 : block >>> 3);
  } while (block & 1 == 0);
  if (flags & 4 != 0) r.take(4);
  if (r.pos != r.data.length) {
    throw const FormatException('Trailing Zstandard data');
  }
  final frame = version == 8
      ? Uint8List.sublistView(r.data, start)
      : (Uint8List(r.data.length - start + 4)
          ..setAll(0, const [40, 181, 47, 253])
          ..setRange(4, r.data.length - start + 4, r.data, start));
  final Uint8List out;
  try {
    out = const ZstdCodec().decode(frame, maxOutputLength: size);
  } on ZstdException {
    throw const FormatException('Corrupt Zstandard payload');
  }
  // The output is a view with up to a 128 KiB block of slack after it. Copy
  // a small output, so a frame of small blocks does not keep the slack.
  return out.buffer.lengthInBytes > 2 * out.length
      ? Uint8List.fromList(out)
      : out;
}
