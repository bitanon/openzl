import 'dart:convert';

import 'package:openzl/openzl.dart';

Future<void> main() async {
  final data = utf8.encode('node=42 ok!\n' * 1000);
  for (final graph in OpenZLGraph.values) {
    for (final checksum in [true, false]) {
      final codec = OpenZLCodec(
        graph: graph,
        recordWidth: 12,
        checksum: checksum,
        maxOutputSize: data.length,
      );
      final encoder = OpenZLEncoder(
        graph: codec.graph,
        recordWidth: codec.recordWidth,
        checksum: codec.checksum,
      );
      final decoder = OpenZLDecoder(maxOutputSize: codec.maxOutputSize);
      final frame = codec.encode(data);
      final bytes = await Stream<List<int>>.fromIterable([
        data.sublist(0, 4),
        data.sublist(4),
      ]).transform(codec.encoder).transform(codec.decoder).single;
      if (encoder.graph != graph ||
          encoder.recordWidth != 12 ||
          encoder.checksum != checksum ||
          decoder.maxOutputSize != data.length ||
          encoder.convert(data).join(',') != frame.join(',') ||
          [
            bytes,
            codec.decode(frame),
            decoder.convert(frame),
            openzl.decode(frame),
          ].any((out) => utf8.decode(out) != utf8.decode(data))) {
        throw StateError('Failed to round-trip $graph, checksum=$checksum');
      }
    }
  }
  print('All OpenZL integration checks passed.');
}
