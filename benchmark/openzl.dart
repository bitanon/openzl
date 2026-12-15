// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:microbench/microbench.dart';
import 'package:openzl/openzl.dart';

/// One-shot byte converters, in report order.
typedef Codecs = Map<String, Codec<List<int>, List<int>>>;

/// All public graphs with the default record width and checksums.
final Codecs graphs = {
  for (final graph in OpenZLGraph.values)
    'OpenZL ${graph.name}': OpenZLCodec(graph: graph),
};

/// The original size sweep, including one complete OpenZL block.
const sizes = {'32 B': 32, '1 KiB': 1024, '1 MiB': 1 << 20};

/// Builds the corpus once in a fixed order, independent of CLI filters.
Map<String, List<Uint8List>> corpus() {
  final random = Random(421);
  final line = 'sensor=12,ts=2026-12-14T15:27:30Z,value=123.45\n'.codeUnits;
  final inputs = <String, List<Uint8List>>{};
  for (final MapEntry(:key, value: size) in sizes.entries) {
    final text = Uint8List(size);
    final counters = ByteData(size);
    final noise = Uint8List(size);
    for (var i = 0; i < size; i++) {
      text[i] = line[i % line.length];
      noise[i] = random.nextInt(256);
    }
    for (var i = 0; i < size; i += 4) {
      counters.setUint32(i, i ~/ 4, Endian.little);
    }
    inputs[key] = [text, Uint8List.sublistView(counters), noise];
  }
  return inputs;
}

/// Column order of each input size in [corpus].
const patterns = ['Text', 'Counters', 'Random'];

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

/// Measure the default codec at every size and all variants at one block.
/// Rows within a column take turns on the very same input.
Future<Comparison> measure(
  Codecs codecs,
  Map<String, List<Uint8List>> inputs, {
  required bool encode,
  StringSink? out,
}) {
  return compareTable(
    title: encode ? 'Encode' : 'Decode',
    columns: patterns,
    suiteHeader: 'Size',
    rowHeader: 'Codec',
    suites: {
      for (final MapEntry(:key, :value) in inputs.entries)
        key: (column) => [
              for (final entry in key == sizes.keys.last
                  ? codecs.entries
                  : codecs.entries.take(1))
                _row(entry.key, entry.value, value[column], encode),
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
      final inputs = corpus();
      await measure(graphs, inputs, encode: true);
      await measure(graphs, inputs, encode: false);
    });
