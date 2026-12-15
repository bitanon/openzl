// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/limits.dart';
import '../core/reader.dart';
import 'nodes.dart';
import 'transforms.dart';

/// The kind of a stream between transforms.
enum Kind {
  /// Bytes.
  serial,

  /// Little-endian integers of 1, 2, 4 or 8 bytes.
  numeric,

  /// Records of a fixed width.
  structure,
}

/// A stream between transforms: its bytes, kind and element width.
final class Data {
  /// A serial stream of [bytes].
  Data(this.bytes);

  /// The stream's bytes.
  Uint8List bytes;

  /// The stream's kind.
  Kind kind = Kind.serial;

  /// The width of an element, in bytes.
  int width = 1;
}

/// Runs the decoder of [node], a transform that reads one stream, and
/// turns [stream] into its output.
///
/// The transform writes at most [limit] bytes and is charged to [budget].
/// An invalid or unsupported transform throws [FormatException].
void restoreNode(
  Node node,
  Data stream,
  int version,
  int limit,
  WorkBudget budget,
) {
  _restore(node, stream, version, limit, budget);
  _check(stream);
}

// Checks that [stream] holds whole elements of a supported width.
void _check(Data stream) {
  final width = stream.width;
  if (stream.bytes.length % width != 0 ||
      (stream.kind == Kind.numeric && !const [1, 2, 4, 8].contains(width))) {
    throw const FormatException('Invalid element width');
  }
}

// Runs a decoder that reads one stream.
void _restore(
  Node node,
  Data stream,
  int version,
  int limit,
  WorkBudget budget,
) {
  final Node(:id, header: h) = node;
  final input = stream.bytes;
  var data = input, kind = stream.kind, width = stream.width;
  if (kind != _inputKind(id)) {
    throw const FormatException('Invalid transform input');
  }
  if (h.isNotEmpty && _headerless.contains(id)) {
    throw const FormatException('Unexpected transform header');
  }
  switch (id) {
    // Conversions relabel the stream.
    case TransformId.fromStruct:
      width = headerValue(h);
      kind = Kind.structure;
    case TransformId.fromNum:
      if (h.length != 1 || h[0] > 3) {
        throw const FormatException('Invalid numeric width');
      }
      width = 1 << h[0];
      kind = Kind.numeric;
    case TransformId.toNum || TransformId.toStruct:
      kind = Kind.serial;
      width = 1;
    case TransformId.toNumBigEndian || TransformId.structToNumBigEndian:
      if (version < 21) {
        throw const FormatException('Big-endian integers require version 21');
      }
      data = restoreBigEndian(data, width, limit);
      if (id == TransformId.toNumBigEndian) {
        kind = Kind.serial;
        width = 1;
      } else {
        kind = Kind.structure;
      }
    case TransformId.fseCounts:
      checkEntropyVersion(version);
      data = restoreFseCounts(data);
      kind = Kind.numeric;
      width = 2;
    // A stream cut into one segment.
    case TransformId.splitN ||
          TransformId.splitNStruct ||
          TransformId.splitNNumeric:
      break;
    // Records of one byte, split into one stream.
    case TransformId.transposeSplit:
      kind = Kind.structure;
    // Records of one field.
    case TransformId.splitByStruct:
      kind = Kind.serial;
      width = 1;
    case TransformId.numToStruct:
      kind = Kind.numeric;
    case TransformId.structToNum:
      kind = Kind.structure;
    // Every other transform writes a new stream.
    case TransformId.constant || TransformId.constantFixed:
      data = restoreConstant(data, h, width, version, limit);
    case TransformId.lz4:
      data = restoreLz4(data, h, version, limit);
    case TransformId.zstd || TransformId.zstdFixed:
      (data, width) = restoreZstd(data, id, version, limit);
      if (id == TransformId.zstdFixed) {
        kind = Kind.structure;
      }
    case TransformId.packBytes || TransformId.packInts:
      (data, width) = restoreBitpack(data, h, id, limit);
      if (id == TransformId.packInts) {
        kind = Kind.numeric;
      }
    case TransformId.transpose:
      (data, width) = restoreTranspose(data, width, limit);
    case TransformId.delta:
      data = restoreDelta(data, h, width, version, limit);
    case TransformId.zigzag:
      data = restoreZigzag(data, width, limit);
    case TransformId.rangePack:
      (data, width) = restoreRangePack(data, width, h, limit);
    case TransformId.divideBy:
      data = restoreDivideBy(data, width, h, version, limit);
    case TransformId.legacyFse ||
          TransformId.legacyHuffman ||
          TransformId.legacyHuffmanStruct:
      (data, width) = restoreLegacyEntropy(data, h, id, version, limit, budget);
      if (id == TransformId.legacyHuffmanStruct) {
        kind = Kind.structure;
      }
    default:
      throw FormatException('Unsupported OpenZL transform $id');
  }
  if (!identical(data, input)) {
    budget.charge(data.length);
  }
  stream
    ..bytes = data
    ..kind = kind
    ..width = width;
}

// The kind of stream the decoder of transform [id] reads.
Kind _inputKind(int id) => switch (id) {
      TransformId.zigzag ||
      TransformId.delta ||
      TransformId.rangePack ||
      TransformId.divideBy ||
      TransformId.toNum ||
      TransformId.structToNum ||
      TransformId.toNumBigEndian ||
      TransformId.structToNumBigEndian ||
      TransformId.splitNNumeric =>
        Kind.numeric,
      TransformId.constantFixed ||
      TransformId.splitNStruct ||
      TransformId.splitByStruct ||
      TransformId.toStruct ||
      TransformId.numToStruct ||
      TransformId.transpose =>
        Kind.structure,
      _ => Kind.serial,
    };

// Transforms that take no private header.
const _headerless = {
  TransformId.toStruct,
  TransformId.transpose,
  TransformId.transposeSplit,
  TransformId.fseCounts,
  TransformId.splitN,
  TransformId.splitNStruct,
  TransformId.splitNNumeric,
  TransformId.toNum,
  TransformId.structToNum,
  TransformId.toNumBigEndian,
  TransformId.structToNumBigEndian,
  TransformId.splitByStruct,
  TransformId.numToStruct,
  TransformId.zigzag,
  TransformId.zstd,
  TransformId.zstdFixed,
};
