// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/reader.dart';

/// One transform of a block.
final class Node {
  /// Transform [id] with its private [header], which reads [inputs]
  /// streams. Its output is the stream [distance] places after its last
  /// input, and its second output, if any, [second] places.
  const Node(this.id, this.header, this.distance, this.inputs,
      [this.second = -1]);

  /// The standard transform ID.
  final int id;

  /// The private header.
  final Uint8List header;

  /// The position of the output, counted from the end of the inputs.
  final int distance;

  /// The number of streams the transform reads.
  final int inputs;

  /// The position of the second output, as [distance], or -1 if there is
  /// none.
  final int second;
}

/// The number of streams the decoder of transform [id] reads, or 0 if the
/// block gives the number.
int inputCount(int id) => switch (id) {
      TransformId.fieldLz => 5,
      TransformId.lz => 4,
      TransformId.sentinel ||
      TransformId.muxLengths ||
      TransformId.floatDeconstruct ||
      TransformId.mergeSorted ||
      TransformId.quantizeOffsets ||
      TransformId.quantizeLengths ||
      TransformId.fse ||
      TransformId.huffman ||
      TransformId.huffmanStruct ||
      TransformId.flatpack ||
      TransformId.tokenize ||
      TransformId.tokenizeNumeric ||
      TransformId.sparseNumbers ||
      TransformId.partition ||
      TransformId.pivcoHuffman =>
        2,
      TransformId.transposeSplit2 => 2,
      TransformId.transposeSplit4 => 4,
      TransformId.transposeSplit8 => 8,
      TransformId.transposeSplit ||
      TransformId.splitByStruct ||
      TransformId.bitSplit ||
      TransformId.splitN ||
      TransformId.splitNStruct ||
      TransformId.splitNNumeric =>
        0,
      _ => 1,
    };

/// Reads a block's transform table, private headers and [stored] streams.
///
/// Returns the transforms in decoding order and the block's streams. Each
/// transform reads the streams after those of the one before it, and
/// writes one later stream, or muxed lengths two. Every other stream is
/// stored, and is given in its place; the streams a transform writes are
/// null. The last stream is the block.
///
/// Only standard transforms are supported: the flags for custom IDs must
/// be zero. Transpose split, split by struct, bit split and the n-way
/// splits read the number of streams the block gives.
(List<Node>, List<Uint8List?>) readPayload(
  ByteReader r,
  int count,
  int stored,
  int version,
) {
  if (count == 0) {
    if (stored != 1) {
      throw const FormatException('Unsupported block layout');
    }
    return (const <Node>[], List<Uint8List?>.filled(1, r.take(r.varint())));
  }
  final bytes = packedSize(count, 1);
  r.zeros(bytes); // Custom IDs.
  // Bit fields are read in place: a view each made 32-byte frames slower.
  final data = r.data;
  final bits = version >= 24 ? 7 : 6;
  final ids = 8 * r.skip(packedSize(count, bits));
  final flags = r.skip(bytes);
  // Header sizes, then the number of inputs of each transform.
  final sizes = List<int>.filled(2 * count, 0);
  for (var i = 0; i < count; i++) {
    if (data[flags + i ~/ 8] & (1 << (i & 7)) != 0) {
      sizes[i] = r.varint() + 1;
    }
  }
  // Every stream but the last is read once.
  var total = 1, chain = true;
  final variable = r.skip(bytes);
  for (var i = 0; i < count; i++) {
    final id = _field(data, ids + i * bits, bits);
    var inputs = inputCount(id);
    final flagged = data[variable + i ~/ 8] & (1 << (i & 7)) != 0;
    if (inputs == 0) {
      // The block gives the number of inputs, if any.
      final min = switch (id) {
        TransformId.transposeSplit => 11,
        TransformId.splitN || TransformId.splitByStruct => 9,
        TransformId.bitSplit => 24,
        _ => 14,
      };
      if (version < min) {
        throw FormatException('OpenZL transform $id requires version $min');
      }
      if (flagged) {
        inputs = r.varint() + 1;
        if (inputs > _inputLimit(version)) {
          throw const FormatException('Too many OpenZL streams');
        }
      } else if (id == TransformId.transposeSplit ||
          id == TransformId.splitByStruct ||
          id == TransformId.bitSplit) {
        throw const FormatException('Invalid transform input');
      }
    } else if (flagged) {
      throw const FormatException('Unsupported block layout');
    }
    sizes[count + i] = inputs;
    total += inputs;
    chain &= inputs == 1;
  }
  // Each transform writes one stream, but muxed lengths two.
  var outputs = count;
  if (version >= 16) {
    final multiple = r.skip(bytes);
    for (var j = 0; j < bytes; j++) {
      if (data[multiple + j] != 0) {
        outputs = _outputs(r, data, multiple, ids, bits, count);
        break;
      }
    }
  }
  // Muxed lengths read two streams, so a chain holds none.
  if (!chain && outputs != count + _muxes(data, ids, bits, count)) {
    throw const FormatException('Invalid transform outputs');
  }
  if (total > _streamLimit(version)) {
    throw const FormatException('Too many OpenZL streams');
  }
  if (stored != total - outputs) {
    throw const FormatException('Unsupported block layout');
  }
  final width = (total - 1).bitLength;
  final distances = 8 * r.skip(packedSize(outputs, width));
  if (chain) {
    // A chain: each transform reads the output of the one before it.
    for (var i = 0; i < count; i++) {
      if (_field(data, distances + i * width, width) != 0) {
        throw const FormatException('Invalid stream distance');
      }
    }
    final length = r.varint();
    final nodes = [
      for (var i = 0; i < count; i++)
        Node(_field(data, ids + i * bits, bits), r.take(sizes[i]), 0, 1),
    ];
    return (nodes, List<Uint8List?>.filled(1, r.take(length)));
  }
  // The distance of each output; a node's outputs are consecutive.
  final places = [
    for (var i = 0; i < outputs; i++)
      _field(data, distances + i * width, width),
  ];
  final written = List<bool>.filled(total, false);
  var end = 0, d = 0;
  for (var i = 0; i < count; i++) {
    end += sizes[count + i];
    final mux = _field(data, ids + i * bits, bits) == TransformId.muxLengths;
    for (final last = d + (mux ? 2 : 1); d < last; d++) {
      final output = end + places[d];
      if (output >= total || written[output]) {
        throw const FormatException('Invalid stream distance');
      }
      written[output] = true;
    }
  }
  final lengths = [for (var i = 0; i < stored; i++) r.varint()];
  d = 0;
  final nodes = <Node>[];
  for (var i = 0; i < count; i++) {
    final id = _field(data, ids + i * bits, bits);
    final distance = places[d++];
    final second = id == TransformId.muxLengths ? places[d++] : -1;
    nodes.add(Node(id, r.take(sizes[i]), distance, sizes[count + i], second));
  }
  var k = 0;
  final streams = [
    for (var i = 0; i < total; i++) written[i] ? null : r.take(lengths[k++]),
  ];
  return (nodes, streams);
}

// Reads the number of outputs of the [count] transforms of IDs of [bits]
// bits at bit [ids] of [data], flagged in the bitmap at [multiple]: only
// muxed lengths writes a second. As in the C library, bits past the last
// transform are ignored. Returns the number of outputs.
int _outputs(
  ByteReader r,
  Uint8List data,
  int multiple,
  int ids,
  int bits,
  int count,
) {
  var outputs = count;
  for (var i = 0; i < count; i++) {
    if (data[multiple + i ~/ 8] & (1 << (i & 7)) != 0) {
      if (_field(data, ids + i * bits, bits) != TransformId.muxLengths) {
        throw const FormatException('Unsupported OpenZL graph');
      }
      if (r.varint() != 0) {
        throw const FormatException('Invalid transform outputs');
      }
      outputs++;
    }
  }
  return outputs;
}

// The number of muxed lengths among the [count] transforms of IDs of
// [bits] bits at bit [ids] of [data].
int _muxes(Uint8List data, int ids, int bits, int count) {
  var muxes = 0;
  for (var i = 0; i < count; i++) {
    if (_field(data, ids + i * bits, bits) == TransformId.muxLengths) {
      muxes++;
    }
  }
  return muxes;
}

// The most streams the C library lets a transform read, and a block hold.
int _inputLimit(int version) =>
    version < 9 ? 32 : (version < 16 ? 1024 : 100000);
int _streamLimit(int version) =>
    version < 9 ? 256 : (version < 16 ? 10000 : 110000);

// The field of [bits] bits at bit [pos] of [data]. A field of at most nine
// bits spans at most two bytes, and one of 17, the widest distance, three.
int _field(Uint8List data, int pos, int bits) {
  final j = pos ~/ 8;
  var word = data[j] | (j + 1 < data.length ? data[j + 1] << 8 : 0);
  if (bits > 9 && j + 2 < data.length) {
    word |= data[j + 2] << 16;
  }
  return (word >>> (pos & 7)) & ((1 << bits) - 1);
}
