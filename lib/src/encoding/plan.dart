// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/writer.dart';

/// One transform of a plan: its ID and private header.
typedef PlanNode = (int id, List<int> header);

/// How the encoder stores one block: a graph of standard transforms and
/// the streams it leaves.
///
/// The nodes are in decoder order: the transform the encoder applies first
/// comes last. A plan either stores [data], or starts with a [join] that
/// reads the streams of its [inputs]; then each of [nodes] consumes one
/// stream and emits one.
final class Plan {
  /// A plan that stores [data] after the transforms in [nodes].
  Plan(this.data, [this.nodes = const []])
      : join = null,
        inputs = const [],
        widths = null;

  /// A plan whose transform [join] reads the streams [inputs] leave, in the
  /// order its decoder takes them, then runs [nodes]. The streams share its
  /// output equally, or as [widths] share each record.
  Plan.join(
    PlanNode this.join,
    this.inputs, [
    this.nodes = const [],
    this.widths,
  ]) : data = _none;

  static final _none = Uint8List(0);

  /// The stream a plan without [join] stores.
  final Uint8List data;

  /// The transform that reads several streams, if any.
  final PlanNode? join;

  /// The plans whose streams [join] reads.
  final List<Plan> inputs;

  /// The transforms after [join] or [data], in the order the decoder undoes
  /// them.
  final List<PlanNode> nodes;

  /// The bytes of each record that the stream of each of [inputs] holds,
  /// or null if they hold equal shares.
  final List<int>? widths;

  /// This plan followed by [more] transforms.
  Plan then(List<PlanNode> more) => join == null
      ? Plan(data, [...nodes, ...more])
      : Plan.join(join!, inputs, [...nodes, ...more], widths);

  /// The transforms of this plan and of its inputs.
  late final int transforms = nodes.length +
      (join == null
          ? 0
          : inputs.fold(1, (count, input) => count + input.transforms));

  /// The bytes of the block before its stored streams: the graph, their
  /// sizes and the private headers.
  late final Uint8List prefix = _chain ? _prefix() : _layout.prefix;

  /// The size of the block, without checksums. Counted without writing the
  /// [prefix] of a short chain, which only the chosen plan needs.
  late final int size = _chain ? _prefixSize() + data.length : _layout.size;

  /// The streams the block stores, in order.
  List<Uint8List> get stored => _chain ? [data] : _layout.stored;

  /// At most the work [WorkBudget] charges to decode this plan to [length]
  /// bytes: each transform that writes a stream, none longer than
  /// [length], and each Huffman table.
  int work(int length) {
    const cost = WorkBudget.transformCost;
    var work = 0;
    for (final (id, _) in nodes) {
      if (!_relabels.contains(id)) {
        work += length + cost;
      }
    }
    final join = this.join;
    if (join != null) {
      work += length + cost;
      if (join.$1 == TransformId.huffman) {
        // A table of at most 2^12 entries, and at most 256 weights.
        work += (1 << 12) + cost + inputs.first.work(256);
      } else if (join.$1 == TransformId.fse) {
        // At most 256 counts of two bytes.
        work += inputs.first.work(512);
      } else {
        // The columns of a split share its output, each a byte of every
        // record unless [widths] says otherwise.
        final widths = this.widths;
        final record = widths?.fold(0, (sum, width) => sum + width);
        for (var i = 0; i < inputs.length; i++) {
          work += inputs[i].work(
            widths == null
                ? length ~/ inputs.length
                : length ~/ record! * widths[i],
          );
        }
      }
    }
    return work;
  }

  // A chain whose header flags fit in one byte, written directly.
  bool get _chain => join == null && nodes.length <= 8;

  late final _Layout _layout = _Layout(this);

  int _prefixSize() {
    final n = nodes.length;
    // The node and stream counts, and the size of [data].
    var size = 2 + varintSize(data.length);
    if (n > 0) {
      // Custom IDs, IDs, header flags, the two empty bitmaps and distances.
      size += 4 + packedSize(n, 7) + packedSize(n, n.bitLength);
    }
    for (final (_, header) in nodes) {
      if (header.isNotEmpty) {
        size += varintSize(header.length - 1) + header.length;
      }
    }
    return size;
  }

  Uint8List _prefix() {
    final n = nodes.length;
    final out = Uint8List(size - data.length)
      ..[0] = n + 1
      ..[1] = 1;
    var p = 2;
    if (n > 0) {
      p++; // No custom IDs.
      final ids = Uint8List(n);
      var flags = 0;
      for (var i = 0; i < n; i++) {
        ids[i] = nodes[i].$1;
        if (nodes[i].$2.isNotEmpty) {
          flags |= 1 << i;
        }
      }
      out.setAll(p, pack(ids, 7));
      p += packedSize(n, 7);
      out[p++] = flags;
      for (final (_, header) in nodes) {
        if (header.isNotEmpty) {
          p = _putVarint(out, p, header.length - 1);
        }
      }
      // No variable outputs or multi-input nodes, and distances of zero.
      p += 2 + packedSize(n, n.bitLength);
    }
    p = _putVarint(out, p, data.length);
    for (final (_, header) in nodes) {
      out.setAll(p, header);
      p += header.length;
    }
    return out;
  }
}

// The transforms that relabel their stream instead of writing one.
const _relabels = {
  TransformId.fromStruct,
  TransformId.fromNum,
  TransformId.toNum,
  TransformId.toStruct,
  TransformId.numToStruct,
  TransformId.structToNum,
};

// The transforms whose number of inputs the block gives.
const _variable = {
  TransformId.transposeSplit,
  TransformId.splitByStruct,
  TransformId.bitSplit,
  TransformId.splitN,
  TransformId.splitNStruct,
  TransformId.splitNNumeric,
};

// A plan with joins, laid out as the decoder reads it: the transforms in
// the order it runs them, each reading the streams after those of the one
// before, and the streams that are stored.
final class _Layout {
  _Layout(Plan plan) {
    _distances[_emit(plan)] = 0;
    final total = _ends.last + 1;
    _stored.sort((a, b) => a.$1.compareTo(b.$1));
    stored = [for (final (_, data) in _stored) data];
    final n = ids.length, bytes = packedSize(n, 1);
    final out = <int>[];
    writeVarint(out, n + 1);
    writeVarint(out, stored.length);
    out.addAll(Uint8List(bytes)); // No custom IDs.
    out.addAll(pack(ids, 7));
    final flags = Uint8List(bytes), variable = Uint8List(bytes);
    for (var i = 0; i < n; i++) {
      if (_headers[i].isNotEmpty) {
        flags[i >>> 3] |= 1 << (i & 7);
      }
      if (_variable.contains(ids[i])) {
        variable[i >>> 3] |= 1 << (i & 7);
      }
    }
    out.addAll(flags);
    for (final header in _headers) {
      if (header.isNotEmpty) {
        writeVarint(out, header.length - 1);
      }
    }
    out.addAll(variable);
    for (var i = 0; i < n; i++) {
      if (_variable.contains(ids[i])) {
        writeVarint(out, _inputs[i] - 1);
      }
    }
    out.addAll(Uint8List(bytes)); // No transform writes two streams.
    out.addAll(pack(Uint32List.fromList(_distances), (total - 1).bitLength));
    var length = 0;
    for (final data in stored) {
      writeVarint(out, data.length);
      length += data.length;
    }
    for (final header in _headers) {
      out.addAll(header);
    }
    prefix = Uint8List.fromList(out);
    size = prefix.length + length;
  }

  /// The transform IDs, in the order the decoder runs them.
  final ids = <int>[];
  final _headers = <List<int>>[], _inputs = <int>[], _ends = <int>[];
  final _distances = <int>[];
  final _stored = <(int, Uint8List)>[];

  late final List<Uint8List> stored;
  late final Uint8List prefix;
  late final int size;

  // Adds the transforms of [plan], those of its inputs first. Returns the
  // index of the transform that writes its stream, or -1 if it stores one.
  int _emit(Plan plan) {
    var producer = -1;
    final join = plan.join;
    if (join != null) {
      final inputs = plan.inputs, k = inputs.length;
      final producers = List<int>.filled(k, -1);
      // The decoder hands a transform its inputs from the last stream back.
      for (var j = k - 1; j >= 0; j--) {
        producers[j] = _emit(inputs[j]);
      }
      producer = _add(join, k);
      final base = _ends[producer] - k;
      for (var j = k - 1; j >= 0; j--) {
        _link(producers[j], inputs[j], base + k - 1 - j);
      }
    }
    for (final node in plan.nodes) {
      final next = _add(node, 1);
      _link(producer, plan, _ends[next] - 1);
      producer = next;
    }
    return producer;
  }

  int _add(PlanNode node, int inputs) {
    ids.add(node.$1);
    _headers.add(node.$2);
    _inputs.add(inputs);
    _ends.add((_ends.isEmpty ? 0 : _ends.last) + inputs);
    _distances.add(0);
    return ids.length - 1;
  }

  // Sends the stream of [plan], which transform [producer] writes or which
  // is stored, to [slot].
  void _link(int producer, Plan plan, int slot) {
    if (producer < 0) {
      _stored.add((slot, plan.data));
    } else {
      _distances[producer] = slot - _ends[producer];
    }
  }
}

// Writes [n] as a varint at [p] of [out] and returns the position after it.
int _putVarint(Uint8List out, int p, int n) {
  while (n >= 128) {
    out[p++] = 128 | (n & 127);
    n >>>= 7;
  }
  out[p++] = n;
  return p;
}
