// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/limits.dart';
import 'layout.dart';
import 'plan.dart';

// Blocks below this size are not searched for records.
const _recordMinimum = 4096;

// The bytes of records that judge how small the whole block gets.
const _sampleSize = 16384;

/// Plans a whole block.
typedef BlockPlanner = Plan Function(Uint8List data);

/// Plans records split into fields of the given widths, in at most the
/// given number of nodes.
typedef FieldsPlanner = Plan Function(
    Uint8List records, List<int> fields, int maxNodes);

/// Plans the block [src], as [whole] plans it or, if it seems to hold
/// records, split into their fields as [split] plans them, in at most
/// [maxNodes] nodes. The bytes after the last whole record take a stream
/// of their own.
///
/// Planning a block both ways takes twice as long, so a sample of the
/// records, planned whole, stands in for it: the split is planned if its
/// estimate saves three sixteenths over the sample's share of the block,
/// and taken if it saves a quarter. A split that saves less is compared
/// with the whole block, and must save a sixteenth, since it decodes in
/// more steps.
Plan recordPlan(
  Uint8List src,
  int maxNodes,
  BlockPlanner whole,
  FieldsPlanner split,
) {
  final n = src.length;
  final width = n < _recordMinimum ? 0 : recordWidth(src);
  if (width == 0) {
    return whole(src);
  }
  final end = n - n % width;
  final records = end == n ? src : Uint8List.sublistView(src, 0, end);
  final (:widths, :size) = recordFields(records, width);
  // The split and the bytes after it take two nodes, each field one.
  if (widths.length > maxNodes - 2) {
    return whole(src);
  }
  final sample = sampleRecords(records, width, _sampleSize);
  final sampled = whole(sample), expected = sampled.size * end / sample.length;
  final other = sample.length == n ? sampled : null;
  // A plan that compresses 16 times leaves little for the split.
  if (size * 16 >= expected * 13 || sampled.size * 16 <= sample.length) {
    return other ?? whole(src);
  }
  final plan = end == n
      ? split(src, widths, maxNodes)
      : Plan.join(
          (TransformId.splitN, const []),
          [
            split(records, widths, maxNodes - 1),
            Plan(Uint8List.sublistView(src, end)),
          ],
          const [],
          [end, n - end],
        );
  final fits = plan.work(n) <= WorkBudget.blockLimit(n);
  if (fits && other == null && plan.size * 4 < expected * 3) {
    return plan;
  }
  final best = other ?? whole(src);
  return fits && plan.size < best.size - best.size ~/ 16 ? plan : best;
}
