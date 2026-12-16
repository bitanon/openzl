// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:typed_data';

import 'package:microbench/microbench.dart';
import 'package:openzl/openzl.dart';

import 'corpus.dart';

/// A one-shot byte converter for one input: graphs that take a record
/// layout get the input's own.
typedef CodecFor = Codec<List<int>, List<int>> Function(Input input);

/// Table rows by name, in report order.
typedef Rows = Map<String, CodecFor>;

/// The row every other one is compared with: the default codec.
const auto = 'OpenZL auto';

/// The pure-Dart Zstandard that OpenZL runs on its streams, which the
/// scorecard compares [auto] with.
const zstandard = 'Zstandard 3';

/// Ends the name of a row that runs C through FFI. These rows show what
/// native code reaches; they are never marked fastest.
const native = ' · native';

/// The default codec, its settings, then every other graph.
final Rows openzl = {
  auto: (_) => const OpenZLCodec(),
  '$auto · level 1': (_) => const OpenZLCodec(level: 1),
  '$auto · level 9': (_) => const OpenZLCodec(level: 9),
  '$auto · level 19': (_) => const OpenZLCodec(level: 19),
  '$auto · no checksum': (_) => const OpenZLCodec(checksum: false),
  for (final graph in OpenZLGraph.values)
    if (graph != OpenZLGraph.auto)
      'OpenZL ${graph.name}': (input) => OpenZLCodec(
            graph: graph,
            recordWidth: input.width,
            fields: input.fields,
          ),
};

/// Prepare each decoder's own frame and verify it outside the timed call.
List<int> checkedFrame(
  String name,
  Codec<List<int>, List<int>> codec,
  Uint8List input,
) {
  final frame = codec.encode(input);
  if (!_sameBytes(codec.decode(frame), input)) {
    throw StateError('$name failed to restore ${input.length} bytes');
  }
  return frame;
}

/// Complete frame lengths of every row on each of [data], which holds one
/// entry per input in [inputs] order, including headers and any checksums.
Map<String, List<int>> frameSizes(Rows rows, List<Uint8List> data) => {
      for (final MapEntry(:key, :value) in rows.entries)
        key: [
          for (var i = 0; i < data.length; i++)
            checkedFrame(key, value(inputs[i]), data[i]).length,
        ],
    };

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

SyncBenchmark _row(
  String name,
  Codec<List<int>, List<int>> codec,
  Uint8List input,
  bool encode,
) {
  late List<int> frame;
  return SyncBenchmark.from(
    name,
    encode ? () => codec.encode(input) : () => codec.decode(frame),
    size: input.length,
    setup: () => frame = checkedFrame(name, codec, input),
  );
}

/// The name of the main suite, one block of each input.
const block = '1 MiB';

/// Measure [rows] on one block of each input, and [small] on the start of
/// each input. Rows within a column take turns on the very same input.
Future<Comparison> measure(
  Rows rows,
  Rows small,
  List<Uint8List> data, {
  required bool encode,
  StringSink? out,
}) {
  return compareTable(
    title: encode ? 'Encode' : 'Decode',
    columns: [for (final input in inputs) input.name],
    suiteHeader: 'Size',
    rowHeader: 'Codec',
    suites: {
      block: (column) => [
            for (final MapEntry(:key, :value) in rows.entries)
              _row(key, value(inputs[column]), data[column], encode),
          ],
      for (final MapEntry(key: size, value: length) in smallSizes.entries)
        size: (column) => [
              for (final MapEntry(:key, :value) in small.entries)
                _row(
                  key,
                  value(inputs[column]),
                  data[column].sublist(0, length),
                  encode,
                ),
            ],
    },
    // Encoded formats differ by design. Setup checks the original bytes
    // for both directions. --verify also compares decoders with each other.
    verify: encode ? false : null,
    out: out,
    renderer: RunSettings.current.renderer ?? const TextRenderer(),
  );
}

Future<void> main(List<String> args) => microbench(args, () async {
      final data = corpus();
      final small = {auto: openzl[auto]!};
      await measure(openzl, small, data, encode: true);
      await measure(openzl, small, data, encode: false);
    });
