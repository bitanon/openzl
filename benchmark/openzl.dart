// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math';
import 'dart:typed_data';

import 'package:microbench/microbench.dart';
import 'package:openzl/openzl.dart';

Future<void> main(List<String> args) => runMain(args, () async {
  final random = Random(421);
  final line = 'sensor=12,ts=2026-12-14T15:27:30Z,value=123.45\n'.codeUnits;
  for (final size in [32, 1024, 1 << 20]) {
    for (final kind in ['text', 'counters', 'random']) {
      final data = Uint8List(size);
      final words = ByteData.sublistView(data);
      for (var i = 0; i < size; i++) {
        switch (kind) {
          case 'text':
            data[i] = line[i % line.length];
          case 'counters':
            if (i % 4 == 0) words.setUint32(i, i ~/ 4, Endian.little);
          default:
            data[i] = random.nextInt(256);
        }
      }
      final frame = openzl.encode(data);
      if (!deepEquals(openzl.decode(frame), data)) {
        throw StateError('Round trip failed');
      }
      await compare('Encode / $kind $size', {
        'openzl': () => openzl.encode(data),
      }, size: size);
      await compare('Decode / $kind $size', {
        'openzl': () => openzl.decode(frame),
      }, size: size);
    }
  }
});
