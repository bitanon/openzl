// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/limits.dart';
import 'nodes.dart';
import 'restore.dart';
import 'transforms.dart';

/// Runs the decoder of [node], a transform that reads several streams, on
/// its [inputs] and returns its output. The C library hands a transform
/// its inputs in reverse order: the first input is the last stream.
///
/// The transform writes at most [limit] bytes and is charged to [budget].
/// An invalid or unsupported transform throws [FormatException].
Data restoreJoin(
  Node node,
  List<Data> inputs,
  int version,
  int limit,
  WorkBudget budget,
) {
  final Node(:id, :header) = node;
  final Uint8List data;
  var kind = Kind.structure, width = inputs.length;
  if (id == TransformId.fieldLz) {
    width = _fieldLzWidth(inputs);
    data = restoreFieldLz(
      [for (final stream in inputs) stream.bytes],
      header,
      width,
      limit,
      budget,
    );
    return Data(data)
      ..kind = kind
      ..width = width;
  }
  if (id == TransformId.fse ||
      id == TransformId.huffman ||
      id == TransformId.huffmanStruct) {
    // A table of counts or weights, then the bits.
    checkEntropyVersion(version);
    final table = inputs[0];
    if (table.kind != Kind.numeric ||
        table.width != (id == TransformId.fse ? 2 : 1) ||
        inputs[1].kind != Kind.serial) {
      throw const FormatException('Invalid transform input');
    }
    final bits = inputs[1].bytes;
    if (id == TransformId.fse) {
      data = restoreFse(table.bytes, bits, header, limit);
      kind = Kind.serial;
      width = 1;
    } else {
      data = restoreHuffman(table.bytes, bits, header, id, limit, budget);
      if (id == TransformId.huffman) {
        kind = Kind.serial;
        width = 1;
      }
    }
    budget.charge(data.length);
    return Data(data)
      ..kind = kind
      ..width = width;
  }
  if (id == TransformId.pivcoHuffman || id == TransformId.partition) {
    // Bytes, weights or partitions, then the bits.
    final bytes = inputs[0];
    if (bytes.kind != Kind.numeric ||
        bytes.width != 1 ||
        inputs[1].kind != Kind.serial) {
      throw const FormatException('Invalid transform input');
    }
    if (id == TransformId.partition) {
      (data, width) =
          restorePartition(bytes.bytes, inputs[1].bytes, header, limit);
      budget.charge(data.length);
      return Data(data)
        ..kind = Kind.numeric
        ..width = width;
    }
    data = restorePivco(
      bytes.bytes,
      inputs[1].bytes,
      header,
      version,
      limit,
      budget,
    );
    budget.charge(data.length);
    return Data(data)
      ..kind = Kind.serial
      ..width = 1;
  }
  if (id == TransformId.splitN ||
      id == TransformId.splitNStruct ||
      id == TransformId.splitNNumeric) {
    return _joinSegments(inputs, id, header, limit, budget);
  }
  if (id == TransformId.lz) {
    // The literals, offsets, literal lengths and match lengths.
    final [literals, offsets, literalLengths, matchLengths] = inputs;
    if (literals.kind != Kind.serial ||
        offsets.kind != Kind.numeric ||
        literalLengths.kind != Kind.numeric ||
        matchLengths.kind != Kind.numeric) {
      throw const FormatException('Invalid transform input');
    }
    data = restoreLz(
      literals.bytes,
      offsets.bytes,
      offsets.width,
      literalLengths.bytes,
      literalLengths.width,
      matchLengths.bytes,
      matchLengths.width,
      header,
      version,
      limit,
    );
    budget.charge(data.length);
    return Data(data);
  }
  if (id == TransformId.sentinel) {
    // The values, then the exceptions.
    final values = inputs[0], exceptions = inputs[1];
    if (values.kind != Kind.numeric || exceptions.kind != Kind.numeric) {
      throw const FormatException('Invalid transform input');
    }
    width = exceptions.width;
    data = restoreSentinel(
      values.bytes,
      values.width,
      exceptions.bytes,
      width,
      header,
      version,
      limit,
    );
    budget.charge(data.length);
    return Data(data)
      ..kind = Kind.numeric
      ..width = width;
  }
  if (id == TransformId.bitSplit) {
    // One stream of integers per field of bits, lowest first.
    for (final stream in inputs) {
      if (stream.kind != Kind.numeric) {
        throw const FormatException('Invalid transform input');
      }
    }
    (data, width) = restoreBits(
      [for (final stream in inputs) stream.bytes],
      [for (final stream in inputs) stream.width],
      header,
      limit,
    );
    budget.charge(data.length);
    return Data(data)
      ..kind = Kind.numeric
      ..width = width;
  }
  if (id == TransformId.mergeSorted) {
    // The bitsets, then the merged values.
    final bitsets = inputs[0], merged = inputs[1];
    if (bitsets.kind != Kind.numeric ||
        merged.kind != Kind.numeric ||
        merged.width != 4) {
      throw const FormatException('Invalid transform input');
    }
    data = restoreMerged(
      bitsets.bytes,
      bitsets.width,
      merged.bytes,
      header,
      version,
      limit,
    );
    budget.charge(data.length);
    return Data(data)
      ..kind = Kind.numeric
      ..width = 4;
  }
  if (id == TransformId.floatDeconstruct) {
    // Signs and fractions, then exponents.
    final signs = inputs[0], exponents = inputs[1];
    if (signs.kind != Kind.structure || exponents.kind != Kind.serial) {
      throw const FormatException('Invalid transform input');
    }
    (data, width) = restoreFloats(
      signs.bytes,
      signs.width,
      exponents.bytes,
      header,
      limit,
    );
    budget.charge(data.length);
    return Data(data)
      ..kind = Kind.numeric
      ..width = width;
  }
  if (id == TransformId.sparseNumbers) {
    // The distances, then the other values.
    final distances = inputs[0], values = inputs[1];
    if (distances.kind != Kind.numeric || values.kind != Kind.numeric) {
      throw const FormatException('Invalid transform input');
    }
    width = values.width;
    data = restoreSparse(
      distances.bytes,
      distances.width,
      values.bytes,
      width,
      header,
      version,
      limit,
    );
    budget.charge(data.length);
    return Data(data)
      ..kind = Kind.numeric
      ..width = width;
  }
  // The transforms below take no header, and ignore one as the C decoder
  // does.
  if (id == TransformId.splitByStruct) {
    // One stream of records per field.
    for (final stream in inputs) {
      if (stream.kind != Kind.structure) {
        throw const FormatException('Invalid transform input');
      }
    }
    data = restoreFields(
      [for (final stream in inputs) stream.bytes],
      [for (final stream in inputs) stream.width],
      limit,
    );
    budget.charge(data.length);
    return Data(data);
  }
  final first = inputs[0], second = inputs[1];
  if (id == TransformId.flatpack) {
    if (first.kind != Kind.serial || second.kind != Kind.serial) {
      throw const FormatException('Invalid transform input');
    }
    data = restoreFlatpack(first.bytes, second.bytes, limit);
    kind = Kind.serial;
    width = 1;
  } else if (id == TransformId.tokenize || id == TransformId.tokenizeNumeric) {
    // The alphabet, then the indices.
    kind = id == TransformId.tokenize ? Kind.structure : Kind.numeric;
    width = first.width;
    if (first.kind != kind || second.kind != Kind.numeric) {
      throw const FormatException('Invalid transform input');
    }
    data = restoreTokenize(
      first.bytes,
      width,
      second.bytes,
      second.width,
      limit,
    );
  } else if (id == TransformId.quantizeOffsets ||
      id == TransformId.quantizeLengths) {
    final codes = inputs[0];
    if (codes.kind != Kind.numeric ||
        codes.width != 1 ||
        inputs[1].kind != Kind.serial) {
      throw const FormatException('Invalid transform input');
    }
    data = restoreQuantize(codes.bytes, inputs[1].bytes, id, limit);
    kind = Kind.numeric;
    width = 4;
  } else {
    // Transpose split, into streams of one byte position each.
    for (final stream in inputs) {
      if (stream.kind != Kind.serial) {
        throw const FormatException('Invalid transform input');
      }
    }
    data = restoreSplit([for (final stream in inputs) stream.bytes], limit);
  }
  budget.charge(data.length);
  return Data(data)
    ..kind = kind
    ..width = width;
}

/// Runs the decoder of muxed lengths on its [inputs], the muxed bytes and
/// the long lengths, and returns its two outputs: the literal lengths and
/// the match lengths.
(Data, Data) restoreMux(
  Node node,
  List<Data> inputs,
  int limit,
  WorkBudget budget,
) {
  final muxed = inputs[0], long = inputs[1];
  if (muxed.kind != Kind.serial || long.kind != Kind.numeric) {
    throw const FormatException('Invalid transform input');
  }
  final width = long.width;
  final (literals, matches) =
      restoreMuxLengths(muxed.bytes, long.bytes, width, node.header, limit);
  budget.charge(2 * literals.length);
  return (
    Data(literals)
      ..kind = Kind.numeric
      ..width = width,
    Data(matches)
      ..kind = Kind.numeric
      ..width = width,
  );
}

// Field LZ reads literal records, 16-bit tokens and three streams of
// 32-bit integers, and writes records like the literals. Returns their
// width.
int _fieldLzWidth(List<Data> inputs) {
  final width = inputs[0].width;
  if (inputs[0].kind != Kind.structure ||
      width & (width - 1) != 0 ||
      inputs[1].kind != Kind.structure ||
      inputs[1].width != 2) {
    throw const FormatException('Invalid transform input');
  }
  for (final stream in inputs.skip(2)) {
    if (stream.kind != Kind.numeric || stream.width != 4) {
      throw const FormatException('Invalid transform input');
    }
  }
  return width;
}

// The n-way splits join their segments, of one kind and width. With no
// segments, the header gives the width; otherwise it is ignored.
Data _joinSegments(
  List<Data> inputs,
  int id,
  Uint8List header,
  int limit,
  WorkBudget budget,
) {
  final kind = switch (id) {
    TransformId.splitN => Kind.serial,
    TransformId.splitNStruct => Kind.structure,
    _ => Kind.numeric,
  };
  if (inputs.isEmpty) {
    final width = header.isEmpty ? 1 : restoreSegmentWidth(header);
    if (kind == Kind.serial && width != 1 ||
        kind == Kind.numeric && !const [1, 2, 4, 8].contains(width)) {
      throw const FormatException('Invalid element width');
    }
    return Data(Uint8List(0))
      ..kind = kind
      ..width = width;
  }
  final width = inputs[0].width;
  for (final stream in inputs) {
    if (stream.kind != kind || stream.width != width) {
      throw const FormatException('Invalid transform input');
    }
  }
  final data = restoreSegments([for (final s in inputs) s.bytes], limit);
  budget.charge(data.length);
  return Data(data)
    ..kind = kind
    ..width = width;
}
