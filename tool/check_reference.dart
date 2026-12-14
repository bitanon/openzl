// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';

import '../test/fixtures/openzl_vectors.dart';

String _hex(List<int> bytes) {
  const alphabet = '0123456789abcdef';
  final units = Uint8List(2 * bytes.length);
  for (var i = 0; i < bytes.length; i++) {
    units[2 * i] = alphabet.codeUnitAt(bytes[i] >>> 4);
    units[2 * i + 1] = alphabet.codeUnitAt(bytes[i] & 15);
  }
  return String.fromCharCodes(units);
}

Future<void> main(List<String> args) async {
  final executable = File(args.single).absolute.path;
  Future<String> reference(
    int graph,
    int version,
    int flags,
    String hex,
  ) async {
    final p = await Process.start(executable, ['$graph', '$version', '$flags']);
    final result = p.stdout.transform(ascii.decoder).join();
    final error = p.stderr.transform(utf8.decoder).join();
    p.stdin.writeln(hex);
    await p.stdin.close();
    if (await p.exitCode != 0) throw StateError(await error);
    return (await result).trim();
  }

  for (final (g, v, f, raw, encoded, _) in openzlVectors) {
    if (await reference(g, v, f, raw) != encoded) {
      throw StateError('Fixture mismatch for graph $g, v$v, flags $f');
    }
  }
  final random = Random(42);
  var count = 0;
  for (final size in [0, 4, 16, 128, 1024, 16384, 131072, 1048580]) {
    for (final graph in OpenZLGraph.values) {
      for (var k = 0; k < 6; k++) {
        final data = Uint8List(size);
        for (var i = 0; i < size; i++) {
          data[i] = switch (k) {
            0 => 65,
            1 => i & 255,
            2 => (i ~/ 2 >>> (8 * (i % 2))) & 255,
            3 => (i ~/ 4 >>> (8 * (i % 4))) & 255,
            4 => random.nextInt(256),
            _ => random.nextInt(8),
          };
        }
        final frame = OpenZLCodec(
          graph: graph,
          checksum: k.isEven,
        ).encode(data);
        final decoded = await reference(-1, 28, 0, _hex(frame));
        if (decoded != _hex(data)) {
          throw StateError('Mismatch for $graph, length $size, case $k');
        }
        count++;
      }
    }
  }
  print('Verified ${openzlVectors.length} C fixtures and $count Dart frames.');
}
