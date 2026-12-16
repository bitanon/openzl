import 'package:openzl/openzl.dart';

import 'harness.dart';

/// Every graph, named, so a new one must be added here.
const graphs = {
  OpenZLGraph.auto: 'smallest candidate',
  OpenZLGraph.store: 'stored bytes',
  OpenZLGraph.bitpack: 'bit packing',
  OpenZLGraph.delta32: '32-bit differences',
  OpenZLGraph.transpose: 'grouped record bytes',
  OpenZLGraph.lz4: 'LZ4',
  OpenZLGraph.zstd: 'Zstandard',
};

// README "Supported graphs": every graph with and without checksums, through
// the codec and through its encoder, each decoded by the default codec.
void graphsApi() {
  section('Supported graphs');
  check('every graph named', graphs.length, OpenZLGraph.values.length);
  for (final MapEntry(key: graph, value: name) in graphs.entries) {
    for (final checksum in [true, false]) {
      final label = '${graph.name} ($name), checksum: $checksum';
      final codec = OpenZLCodec(
        graph: graph,
        recordWidth: 3,
        level: 9,
        checksum: checksum,
      );
      final encoder = OpenZLEncoder(
        graph: codec.graph,
        recordWidth: codec.recordWidth,
        level: codec.level,
        checksum: codec.checksum,
      );
      final frame = run('$label: encode', () => codec.encode(pixels));
      if (frame == null) continue;
      check(
        '$label: encoder fields',
        '${encoder.graph} ${encoder.recordWidth} ${encoder.level} '
            '${encoder.checksum}',
        '$graph 3 9 $checksum',
      );
      check(
        '$label: encoder agrees',
        same(encoder.convert(pixels), frame),
        true,
      );
      check('$label: openzl decodes', same(openzl.decode(frame), pixels), true);
    }
  }

  // The README's interleaved RGB samples.
  const rgb = OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3);
  final frame = rgb.encode([12, 35, 70, 12, 36, 71, 12, 37, 72]);
  check(
    'README RGB example',
    openzl.decode(frame).join(','),
    '12,35,70,12,36,71,12,37,72',
  );
}
