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
      for (var k = 0; k < _patterns; k++) {
        final data = _pattern(k, size, random);
        final frame = OpenZLCodec(
          graph: graph,
          level: const [3, 1, 9, 19, 22][k % 5],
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
  // Records split into a stream per byte position: transposeSplit takes
  // its count of inputs from the block for widths other than 2, 4 and 8.
  for (final width in [3, 4, 16]) {
    final records = Uint8List(width * 20000);
    for (var i = 0; i < records.length; i++) {
      records[i] =
          i % width == 0 ? i ~/ width : const [0, 0, 1, 7][random.nextInt(4)];
    }
    final frame = OpenZLCodec(
      graph: OpenZLGraph.transpose,
      recordWidth: width,
    ).encode(records);
    if (await reference(-1, 28, 0, _hex(frame)) != _hex(records)) {
      throw StateError('Mismatch for records of $width bytes');
    }
    count++;
  }
  // Records split by field: splitByStruct takes its count of inputs from
  // the block. Fields of each width over two blocks, fields that share the
  // transforms of a block or are stored, and a block planned whole.
  for (final (widths, records) in [
    ([4, 4, 2, 2, 4], 16384),
    ([3, 1, 8, 5], 70000),
    (List.filled(20, 4), 2048),
    (List.filled(40, 1), 4096),
    (List.filled(63, 2), 9000),
    ([1, 2], 10),
  ]) {
    final data = _fields(widths, records, random);
    final frame = OpenZLCodec(
      graph: OpenZLGraph.fields,
      fields: widths,
    ).encode(data);
    if (await reference(-1, 28, 0, _hex(frame)) != _hex(data)) {
      throw StateError('Mismatch for fields of $widths bytes');
    }
    count++;
  }
  // Records that the automatic graph finds: split by field, with the bytes
  // after the last record joined by splitN, in one block and in several
  // that cut records anywhere.
  for (final (widths, records, rest) in [
    ([4, 4, 2, 2, 4], 16384, 0),
    ([4, 4, 2, 2, 4], 1000, 9),
    ([8, 4, 1], 3000, 7),
    ([3, 1, 8, 5], 140000, 11),
    ([4, 4, 4], 200000, 0),
    (List.filled(16, 4), 20000, 0), // More than 64 transforms.
    (List.filled(16, 4), 600, 5), // As many as so few records may spend.
  ]) {
    final data = (BytesBuilder()
          ..add(_fields(widths, records, random))
          ..add(List.filled(rest, 0xa5)))
        .takeBytes();
    if (await reference(-1, 28, 0, _hex(openzl.encode(data))) != _hex(data)) {
      throw StateError('Mismatch for records of $widths bytes');
    }
    count++;
  }
  // Meta's Huffman, FSE and PIVCO Huffman graphs cut 1 MiB into more than
  // 64 transforms: their fixtures' inputs, repeated, decode here.
  var large = 0;
  for (final graph in [21, 22, 31]) {
    final unit = openzlVectors.firstWhere((v) => v.$1 == graph).$4;
    final data = unit * ((2 << 20) ~/ unit.length);
    final frame = await reference(graph, 28, 3, data);
    if (_hex(openzl.decode(_bytes(frame))) != data) {
      throw StateError('Mismatch for C graph $graph on 1 MiB');
    }
    large++;
  }
  print('Verified ${openzlVectors.length} C fixtures, $large C frames of '
      '1 MiB and $count Dart frames.');
}

Uint8List _bytes(String hex) => Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);

const _patterns = 21;

// [size] bytes of pattern [k]: bytes, then integers and text that steer
// the automatic graph to each of its plans.
Uint8List _pattern(int k, int size, Random random) {
  final data = Uint8List(size);
  final view = ByteData.sublistView(data);
  if (k == 13) {
    // Mostly four values, sometimes any of 64: Huffman.
    for (var i = 0; i < size; i++) {
      data[i] = random.nextInt(4) == 0 ? random.nextInt(64) : random.nextInt(4);
    }
    return data;
  }
  if (k == 14) {
    // Mostly zeros, sometimes any of 16: FSE.
    for (var i = 0; i < size; i++) {
      data[i] = random.nextInt(16) == 0 ? random.nextInt(16) : 0;
    }
    return data;
  }
  if (k == 19 || k == 20) {
    // One channel, or pixels of three, in steps of -2 to 2: differences,
    // Huffman or FSE coded.
    final channels = k == 19 ? 1 : 3, last = [40, 120, 200];
    for (var i = 0; i < size; i++) {
      final c = i % channels;
      data[i] = last[c] = (last[c] + random.nextInt(5) - 2) & 255;
    }
    return data;
  }
  if (k < 6) {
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
    return data;
  }
  if (k == 8) {
    const words = ['openzl ', 'frame ', 'graph ', 'zstd ', 'block\n', 'lz4 '];
    final text = StringBuffer();
    while (text.length < size) {
      text.write(words[random.nextInt(words.length)]);
    }
    return Uint8List.fromList(text.toString().codeUnits.sublist(0, size));
  }
  // Integers of 4 or 8 bytes, the last bytes of a partial one left zero.
  var x = 1.0;
  var t = 1765880000000000;
  for (var i = 0; i + 8 <= size; i += 8) {
    switch (k) {
      case 6: // 64-bit timestamps with jitter: range-packed deltas.
        t += 1000000 + random.nextInt(50000);
        view.setInt64(i, t, Endian.little);
      case 7: // A 64-bit stride.
        view.setInt64(i, i * 0x10000000 - 5, Endian.little);
      case 9: // float32 walks in steps of 0.01: ZigZag deltas, split or
        // not, or tokenized with deltas of the indices.
        for (var j = 0; j < 8; j += 4) {
          x += (random.nextDouble() - 0.5) * 0.1;
          view.setFloat32(i + j, (x * 100).round() / 100, Endian.little);
        }
      case 10: // Small codes: a stream per byte position, or tokenized.
        for (var j = 0; j < 8; j += 4) {
          view.setUint32(
              i + j, const [0, 0, 1, 3, 404][random.nextInt(5)], Endian.little);
        }
      case 11: // A float64 walk: transposed ZigZag deltas.
        x *= 1 + (random.nextDouble() - 0.5) * 0.002;
        view.setFloat64(i, x, Endian.little);
      case 15: // 300 codes of 32 bits: tokenized with 2-byte indices.
        for (var j = 0; j < 8; j += 4) {
          view.setUint32(i + j, random.nextInt(300) * 1000003, Endian.little);
        }
      case 16: // 12 values of 64 bits: tokenized as 8-byte integers.
        view.setInt64(
            i, (random.nextInt(12) + 1) * 0x0123456789abcdef, Endian.little);
      case 17: // Normal float32 weights: a stream per byte position.
        for (var j = 0; j < 8; j += 4) {
          view.setFloat32(i + j, _normal(random) * 0.02, Endian.little);
        }
      case 18: // Normal float64 weights: a stream per byte position.
        view.setFloat64(i, _normal(random) * 0.02, Endian.little);
      default: // 32-bit deltas of 1000 plus 0 to 99: range-packed.
        for (var j = 0; j < 8; j += 4) {
          t += 1000 + random.nextInt(100);
          view.setUint32(i + j, t & 0xffffffff, Endian.little);
        }
    }
  }
  return data;
}

// [count] records of fields of [widths] bytes: by turns a counter, codes
// of four values, a time, letters and codes of 300 values.
Uint8List _fields(List<int> widths, int count, Random random) {
  final out = BytesBuilder();
  final times = List.filled(widths.length, 0);
  for (var i = 0; i < count; i++) {
    for (var f = 0; f < widths.length; f++) {
      times[f] += 1000 + random.nextInt(50);
      final value = switch (f % 5) {
        0 => i,
        1 => const [0, 0, 1, 9][random.nextInt(4)],
        2 => times[f],
        3 => 'abcde'.codeUnitAt(random.nextInt(5)),
        _ => random.nextInt(300) * 1000003,
      };
      for (var b = 0; b < widths[f]; b++) {
        out.addByte(b < 4 ? value >>> (8 * b) & 255 : 0);
      }
    }
  }
  return out.takeBytes();
}

// A normally distributed number, by the Box-Muller transform.
double _normal(Random random) =>
    sqrt(-2 * log(1 - random.nextDouble())) * cos(2 * pi * random.nextDouble());
