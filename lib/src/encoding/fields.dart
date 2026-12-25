// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show max;
import 'dart:typed_data';

import '../algorithms/transpose.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/writer.dart';
import 'plan.dart';

/// The most transforms of a block split into fields. Few fields take more
/// than ten, and decoders, this library's and Meta's, up to 19,999 a block.
const _mostNodes = 1024;

/// Plans one field in at most the given number of nodes, which trimming a
/// split relies on. A field is wide if its values take more than a byte.
typedef FieldPlanner = Plan Function(Uint8List field, int maxNodes, bool wide);

/// Splits the records of [src] into fields of the [widths] given, each
/// stored in streams of its own as [planner] plans it.
///
/// The fields take the transforms they want while decoding them costs no
/// more than [limit]. Small blocks may spend little work, and each transform
/// costs some, so there the fields take fewer, down to [nodes] in all with
/// the split, even if those still pass [limit]. With less than three
/// quarters of the transforms they want, the plan is `short`: a plan of the
/// whole block is then often smaller, and otherwise seldom.
({Plan plan, bool short}) splitPlan(
  Uint8List src,
  List<int> widths,
  int nodes,
  int limit,
  FieldPlanner planner,
) {
  final k = widths.length;
  final fields =
      splitFields(src, widths, widths.fold(0, (sum, width) => sum + width));
  Plan field(int f, int maxNodes) => maxNodes == 0
      ? Plan(fields[f])
      : planner(fields[f], maxNodes, widths[f] > 1);
  final n = src.length;
  // The split and the conversion of each field take k + 1 nodes, and the
  // fields share the rest. Each is planned with all of them first.
  final most = _mostNodes - 1 - k, fewest = nodes - 1 - k;
  final plans = [for (var f = 0; f < k; f++) field(f, most)];
  Plan joined() => Plan.join(
        (TransformId.splitByStruct, const []),
        [
          for (var f = 0; f < k; f++)
            plans[f].then([(TransformId.fromStruct, varint(widths[f]))]),
        ],
        const [],
        widths,
      );

  // Counted here, not read from each plan: native code of Dart 3.14.4 left
  // this loop early when it read a late field of the plan it replaces.
  var taken = _shrink(plans, most, field);
  final wanted = taken;
  var plan = joined();
  var over = plan.work(n) - limit;
  // Every transform less saves its fixed cost and about a pass over a
  // field, unless it only relabels its stream: then another pass follows.
  final each = WorkBudget.transformCost + n ~/ k;
  while (over > 0 && taken > fewest) {
    taken = _shrink(plans, max(fewest, taken - (over / each).ceil()), field);
    plan = joined();
    over = plan.work(n) - limit;
  }
  return (plan: plan, short: taken * 4 < wanted * 3);
}

// Plans [plans] again with [field] until they take at most [spare] nodes in
// all, and returns how many they take. While they take too many, the field
// that takes the most is planned in fewer, but not in fewer than an equal
// share. Each pass takes a node or more from a field above its share, so
// the passes end.
int _shrink(
  List<Plan> plans,
  int spare,
  Plan Function(int f, int maxNodes) field,
) {
  final k = plans.length, share = spare ~/ k;
  var total = plans.fold(0, (sum, plan) => sum + plan.transforms);
  while (total > spare) {
    var most = 0;
    for (var f = 1; f < k; f++) {
      if (plans[f].transforms > plans[most].transforms) {
        most = f;
      }
    }
    final used = plans[most].transforms;
    plans[most] = field(most, max(share, used - (total - spare)));
    total += plans[most].transforms - used;
  }
  return total;
}
