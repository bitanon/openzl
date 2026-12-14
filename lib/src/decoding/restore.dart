// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/limits.dart';
import '../core/reader.dart';
import 'nodes.dart';
import 'transforms.dart';

/// Undoes the transforms in [nodes], with their private [headers], on
/// [data], the stream a block stores, and returns the block's bytes.
///
/// Each transform writes at most [limit] bytes and is charged to [budget].
/// An invalid or unsupported chain throws [FormatException].
Uint8List restoreBlock(
  Uint8List data,
  List<Node> nodes,
  List<Uint8List> headers,
  int version,
  int limit,
  WorkBudget budget,
) {
  var width = 1;
  var kind = _Kind.serial;
  for (var i = 0; i < nodes.length; i++) {
    final (id, _) = nodes[i];
    final h = headers[i];
    final input = data;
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
        kind = _Kind.structure;
      case TransformId.fromNum:
        if (h.length != 1 || h[0] > 3) {
          throw const FormatException('Invalid numeric width');
        }
        width = 1 << h[0];
        kind = _Kind.numeric;
      case TransformId.toNum || TransformId.toStruct:
        kind = _Kind.serial;
        width = 1;
      case TransformId.numToStruct:
        kind = _Kind.numeric;
      case TransformId.structToNum:
        kind = _Kind.structure;
      // Every other transform writes a new stream.
      case TransformId.constant || TransformId.constantFixed:
        data = restoreConstant(data, h, width, version, limit);
      case TransformId.lz4:
        data = restoreLz4(data, h, version, limit);
      case TransformId.zstd || TransformId.zstdFixed:
        (data, width) = restoreZstd(data, id, version, limit);
        if (id == TransformId.zstdFixed) {
          kind = _Kind.structure;
        }
      case TransformId.packBytes || TransformId.packInts:
        (data, width) = restoreBitpack(data, h, id, limit);
        if (id == TransformId.packInts) {
          kind = _Kind.numeric;
        }
      case TransformId.transpose:
        (data, width) = restoreTranspose(data, width, limit);
      case TransformId.delta:
        data = restoreDelta(data, h, width, version, limit);
      case TransformId.zigzag:
        data = restoreZigzag(data, width, limit);
      default:
        throw FormatException('Unsupported OpenZL transform $id');
    }
    if (!identical(data, input)) {
      budget.charge(data.length);
    }
    if (data.length % width != 0 ||
        (kind == _Kind.numeric && !const [1, 2, 4, 8].contains(width))) {
      throw const FormatException('Invalid element width');
    }
  }
  if (kind != _Kind.serial) {
    throw const FormatException('Expected serial output');
  }
  return data;
}

// The kind of stream between two transforms.
enum _Kind { serial, numeric, structure }

// The kind of stream the decoder of transform [id] reads.
_Kind _inputKind(int id) => switch (id) {
  TransformId.zigzag ||
  TransformId.delta ||
  TransformId.toNum ||
  TransformId.structToNum => _Kind.numeric,
  TransformId.constantFixed ||
  TransformId.toStruct ||
  TransformId.numToStruct ||
  TransformId.transpose => _Kind.structure,
  _ => _Kind.serial,
};

// Transforms that take no private header.
const _headerless = {
  TransformId.toStruct,
  TransformId.transpose,
  TransformId.toNum,
  TransformId.structToNum,
  TransformId.numToStruct,
  TransformId.zigzag,
  TransformId.zstd,
  TransformId.zstdFixed,
};
