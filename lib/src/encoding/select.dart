// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/lz4.dart';
import '../algorithms/transpose.dart' show transposeBytes;
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/writer.dart';
import '../graph.dart';
import 'backend.dart';
import 'entropy.dart';
import 'fields.dart';
import 'numeric.dart';
import 'plan.dart';
import 'records.dart';
import 'tokens.dart';

/// Chooses how to store [src], one block, with [graph]. [width] is the
/// record width for [OpenZLGraph.transpose], [level] the Zstandard level
/// and [fields] the widths of the fields for [OpenZLGraph.fields].
Plan choosePlan(
  Uint8List src,
  OpenZLGraph graph,
  int width, [
  int level = 3,
  List<int> fields = const [4],
]) {
  if (src.isEmpty) {
    return Plan(src);
  }
  return switch (graph) {
    OpenZLGraph.auto => recordPlan(
        src,
        _maxNodes,
        (data) => _autoPlan(data, _maxNodes, level, tokens: true),
        _fieldPlanner(level),
      ),
    OpenZLGraph.store => Plan(src),
    OpenZLGraph.bitpack => _bitpackPlan(src, scanBytes(src).$1),
    OpenZLGraph.delta32 => deltaPlan(src, 4)!,
    OpenZLGraph.transpose => _recordPlan(src, width, level),
    OpenZLGraph.fields => _fieldsPlan(src, fields, level),
    OpenZLGraph.lz4 => _lz4Plan(src),
    OpenZLGraph.zstd =>
      Plan(compressZstd(src, level), [(TransformId.zstd, const [])]),
  };
}

// The most transforms of a block, but for one split into fields whose
// decoding stays within the work limit: see [splitPlan].
const _maxNodes = 64;

/// The most fields a record may have: the split and a conversion for each
/// field take a node.
const maxFields = _maxNodes - 1;

/// Plans one column of a block split by byte position, in at most
/// [maxNodes] nodes, as the automatic graph does at Zstandard [level].
Plan autoColumnPlan(Uint8List column, int maxNodes, int level) =>
    _autoPlan(column, maxNodes, level, column: true);

// Compares candidate sizes, headers included, and keeps the smallest, of
// at most [maxNodes] nodes. Zstandard compresses at [level]. A [column] of
// a split block is not split again, and only a block or a field of one may
// be tokenized, given [tokens]. A [wide] stream is known to hold integers
// of more than a byte. For [rival], see [reshapePlan].
Plan _autoPlan(
  Uint8List src,
  int maxNodes,
  int level, {
  bool column = false,
  bool tokens = false,
  bool wide = false,
  int? Function()? rival,
}) {
  final n = src.length;
  final stored = Plan(src);
  if (n <= 8) {
    return stored;
  }
  final (bits, same) = scanBytes(src);
  if (same) {
    final constant = Plan(src.sublist(0, 1), [
      (TransformId.constant, varint(n)),
    ]);
    return constant.size < stored.size ? constant : stored;
  }
  // Bound the other candidates by the cheapest known block. Repeated
  // patterns can make this substantially smaller than even one bit/byte.
  final lz = stored.size > 20 ? _lz4Plan(src) : null;
  final budget = min(stored.size, lz?.size ?? stored.size);
  var best = stored;
  if (bits < 8 && n * bits <= budget * 8) {
    final packed = _bitpackPlan(src, bits);
    if (packed.size < best.size) {
      best = packed;
    }
  }
  // Numeric plans take up to five nodes. A column holds one byte of each
  // integer.
  if (n >= 32 && maxNodes >= 5) {
    for (final width in column ? const [1] : const [4, 2, 1, 8]) {
      // A plan that compresses 16 times leaves little for another width.
      if (best.size * 16 <= n) {
        break;
      }
      // Below 64 bytes, the headers of 8-byte deltas outweigh their gain.
      if (n % width != 0 || (width == 8 && n < 64)) {
        continue;
      }
      final plan = numericPlan(src, width, min(budget, best.size));
      if (plan != null && plan.size < best.size) {
        best = plan;
      }
    }
  }
  if (lz != null && lz.size < best.size) {
    best = lz;
  }
  // Huffman or FSE, for bytes of uneven frequencies that repeat few
  // strings. They decode slower than the plans above, so they must save a
  // sixteenth, as a whole split did before its columns were planned.
  int target() => column ? best.size : best.size - (best.size >>> 4);
  final long = n >= (column ? columnEntropyMinimum : entropyMinimum);
  if (long &&
      maxNodes >= 2 &&
      best.size * 16 > n &&
      entropyMayWin(src, target())) {
    best = entropyPlan(src, byteCounts(src), target()) ?? best;
  }
  // The same for the differences between bytes. Bytes that change little
  // from one to the next are samples of their own, not parts of integers,
  // so the plans for integers below would only take time.
  var smooth = false;
  if (long && maxNodes >= steppedNodes && best.size * 16 > n) {
    final stepped = steppedPlan(src, target());
    if (stepped != null) {
      best = stepped;
      smooth = !wide;
    }
  }
  // Integers that repeat few values: those values and an index into them
  // for each integer. Their streams are not tokenized again. It adds a pass
  // and a stream to decode, so it must save a sixteenth over every other
  // plan, Zstandard's below included.
  Plan? tokenized;
  if (tokens &&
      !smooth &&
      maxNodes >= tokenNodes &&
      n >= tokenizeMinimum &&
      best.size * 16 > n) {
    tokenized = tokenPlan(
      src,
      best.size - (best.size >>> 4),
      maxNodes,
      (data, nodes, column) => _autoPlan(data, nodes, level, column: column),
      text: bits < 8,
    );
  }
  // Zstandard, unless the cheaper plans already compress 16 times or to
  // fewer bytes than its setup time is worth. Beside tokens it wins only if
  // they do not save a sixteenth over it, so only a plan of at most 16/15
  // of their size counts: a tighter bound, which its sample must promise
  // before the whole block is compressed. Above [fastLevel] it wins only if
  // it is no larger, which the sample need not promise.
  if (n >= zstdMinimum && best.size * 16 > n && best.size >= 128) {
    final reshaped = reshapePlan(
      src,
      best.size,
      maxNodes,
      level,
      (data, nodes) => autoColumnPlan(data, nodes, level),
      integers: !column && !smooth,
      below:
          tokenized == null ? null : tokenized.size + tokenized.size ~/ 15 + 1,
      lz4: lz?.size,
      rival: rival,
    );
    if (reshaped != null) {
      final margin = level > fastLevel ? 0 : reshaped.size >>> 4;
      if (tokenized == null || tokenized.size >= reshaped.size - margin) {
        return reshaped;
      }
    }
  }
  return tokenized ?? best;
}

// Packs the bytes of [src] in as few bits as the largest needs.
Plan _bitpackPlan(Uint8List src, int bits) => Plan(pack(src, bits), [
      (TransformId.packBytes, packHeader(src.length, bits, 1)),
    ]);

// Groups the records of [width] bytes in [src] by byte position, then
// stores the result with [_autoPlan] in one stream, or each position in a
// stream of its own, whichever is smaller.
Plan _recordPlan(Uint8List src, int width, int level) {
  final transposed = transposeBytes(src, width);
  // The split and its conversion take two nodes, each column at least one.
  final splits = width >= 2 && width <= _maxNodes - 2;
  late final split = columnPlan(
    transposed,
    width,
    (data, nodes) => autoColumnPlan(data, nodes, level),
    min(8, (_maxNodes - 2) ~/ width),
  );
  // Above [fastLevel], Zstandard need not promise less than the split: its
  // time counts less than what the promise may miss.
  final whole = _autoPlan(
    transposed,
    5,
    level,
    rival: splits && level <= fastLevel ? () => split?.size : null,
  ).then([
    (TransformId.fromStruct, varint(src.length ~/ width)),
    (TransformId.transpose, const []),
    (TransformId.toStruct, const []),
  ]);
  // Splitting what already compresses 16 times gains little, and what does
  // not compress at all, nothing.
  if (!splits || whole.size * 16 <= src.length || whole.size >= src.length) {
    return whole;
  }
  return (split?.size ?? whole.size) < whole.size ? split! : whole;
}

// Splits the records of [src] into fields of the [widths] given. A block
// the split would not make smaller than storing it, or whose decoding
// would spend more than a frame of its size may, is planned whole, and so
// is one that is smaller whole than with fields short of transforms.
Plan _fieldsPlan(Uint8List src, List<int> widths, int level) {
  final n = src.length, limit = WorkBudget.blockLimit(n);
  final (plan: split, :short) =
      splitPlan(src, widths, _maxNodes, limit, _fieldPlanner(level));
  final pays = split.size < Plan(src).size && split.work(n) <= limit;
  if (pays && !short) {
    return split;
  }
  final whole = _autoPlan(src, _maxNodes, level, tokens: true);
  return pays && split.size < whole.size ? split : whole;
}

// Plans the fields of a record as the automatic graph does at Zstandard
// [level], tokens included.
FieldPlanner _fieldPlanner(int level) => (field, maxNodes, wide) =>
    _autoPlan(field, maxNodes, level, tokens: true, wide: wide);

// Compresses [src] with LZ4.
Plan _lz4Plan(Uint8List src) =>
    Plan(compressLz4(src), [(TransformId.lz4, varint(src.length))]);
