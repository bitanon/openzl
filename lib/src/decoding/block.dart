// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/checksum.dart';
import '../core/limits.dart';
import '../core/reader.dart';
import 'header.dart';
import 'join.dart';
import 'nodes.dart';
import 'restore.dart';

/// Reads a block of [frame] and returns its bytes, at most [remaining], or
/// null at the end of a frame of version 21 or later. Older frames hold one
/// block.
Uint8List? readBlock(
  ByteReader r,
  FrameHeader frame,
  int remaining,
  WorkBudget budget,
) {
  final version = frame.version;
  final modern = version >= 21;
  final start = modern ? r.pos : 0;
  final count = version == 8 ? r.byte() : r.varint();
  if (modern && count == 0) {
    return null;
  }
  final n = modern ? count - 1 : count;
  final streams = version == 8 ? r.byte() : r.varint();
  final flags = modern ? frame.flags : r.byte();
  // The C library takes fewer than 10,000 transforms a block before
  // version 20, and fewer than 20,000 from it. Version 8 counts at most 255.
  if (n >= (version < 20 ? 10000 : 20000)) {
    throw const FormatException('Too many OpenZL transforms');
  }
  if (!modern && flags > 3) {
    throw const FormatException('Unsupported block layout');
  }
  final (nodes, slots) = readPayload(r, n, streams, version);
  final content = flags & 1 == 0 ? null : r.read32();
  if (flags & 2 != 0) {
    final compressed = Uint8List.sublistView(r.data, start, r.pos);
    if (hash32(compressed) != r.read32()) {
      throw const FormatException('Invalid block checksum');
    }
  }
  // Streams between transforms may pass the output by the largest table
  // of Huffman weights, which a small block may still hold.
  final block = _run(slots, nodes, version, remaining + (64 << 10), budget);
  checkOutputSize(block.length, remaining);
  if (content != null && content != hash32(block)) {
    throw const FormatException('Invalid content checksum');
  }
  // A stored block, or one only relabeled, views the frame, which may be
  // the caller's input.
  if (nodes.isEmpty) {
    return Uint8List.fromList(block);
  }
  for (var i = 0; i < slots.length; i++) {
    if (identical(slots[i], block)) {
      return Uint8List.fromList(block);
    }
  }
  return block;
}

// Runs [nodes] on the block's [streams], as `readPayload` returns them,
// and returns the last stream.
@pragma('vm:prefer-inline')
Uint8List _run(
  List<Uint8List?> streams,
  List<Node> nodes,
  int version,
  int limit,
  WorkBudget budget,
) {
  if (nodes.isEmpty) {
    return streams[0]!;
  }
  // Stored streams are serial. The only stream of an n-way split with no
  // inputs is its output.
  final first = streams[0];
  if (streams.length == 1 && first != null) {
    // A chain: each transform reads the output of the one before it.
    final stream = Data(first);
    for (var i = 0; i < nodes.length; i++) {
      restoreNode(nodes[i], stream, version, limit, budget);
    }
    return _serial(stream);
  }
  return _join(streams, nodes, version, limit, budget);
}

// Runs [nodes] that read or write several of the block's [streams], and
// returns the last stream. Kept out of `_run`, which is inlined: a larger
// `_run` made chains of one transform slower.
@pragma('vm:never-inline')
Uint8List _join(
  List<Uint8List?> streams,
  List<Node> nodes,
  int version,
  int limit,
  WorkBudget budget,
) {
  // A transform writes only streams after its inputs, so each stream is
  // written before a transform reads it.
  final slots = [for (final s in streams) s == null ? null : Data(s)];
  var end = 0;
  for (final node in nodes) {
    final base = end;
    end += node.inputs;
    if (node.inputs == 1) {
      final output = slots[base]!;
      restoreNode(node, output, version, limit, budget);
      slots[base] = null;
      slots[end + node.distance] = output;
      continue;
    }
    final inputs = [for (var i = end - 1; i >= base; i--) slots[i]!];
    slots.fillRange(base, end, null);
    if (node.second < 0) {
      slots[end + node.distance] =
          restoreJoin(node, inputs, version, limit, budget);
    } else {
      // Muxed lengths write the literal lengths, then the match lengths.
      final (literals, matches) = restoreMux(node, inputs, limit, budget);
      slots[end + node.distance] = literals;
      slots[end + node.second] = matches;
    }
  }
  return _serial(slots.last!);
}

// The bytes of the block's last [stream], which must be serial.
Uint8List _serial(Data stream) {
  if (stream.kind != Kind.serial) {
    throw const FormatException('Expected serial output');
  }
  return stream.bytes;
}
