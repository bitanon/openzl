// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';
import 'package:openzl/src/core/checksum.dart';
import 'package:openzl/src/core/format.dart';
import 'package:openzl/src/encoding/select.dart';
import 'package:test/test.dart';

import 'fixtures/openzl_vectors.dart';
import 'utils.dart';

void main() {
  group('OpenZL known answers', () {
    for (final (g, v, f, raw, encoded, graph) in openzlVectors) {
      test('C graph $g v$v flags $f, ${raw.length ~/ 2} bytes', () {
        final input = fromHex(raw);
        final frame = fromHex(encoded);
        expect(openzl.decode(frame), input);
        if (graph != null) {
          expect(
            OpenZLCodec(graph: graph, checksum: f == 3).encode(input),
            frame,
          );
        }
      });
    }
    test('XXH3 low word on both arithmetic paths', () {
      // Content checksum in the C encoder's "abc" fixture.
      final data = fromHex('616263');
      expect(hash32(data, useBytes: true), 0x892f3950);
      expect(hash32(data), 0x892f3950);
    });
    test('OpenZL transpose specification, two columns', () {
      // src/openzl/codecs/transpose/spec.md. Verified by the C decoder.
      final frame = fromHex(
        'dca5b1d700010904010006410101000000000804313233346162636400',
      );
      final input = '1a2b3c4d'.codeUnits;
      const codec = OpenZLCodec(
        graph: OpenZLGraph.transpose,
        recordWidth: 2,
        checksum: false,
      );
      expect(codec.encode(input), frame);
      expect(codec.decode(frame), input);
    });
    group('Field LZ sequences the C encoder never writes', () {
      // Built from decode_field_lz.c: the fixtures' seven transforms, with
      // records of the given width. Each output is the C decoder's.
      String frame(int size, String sizes, String headers, String streams) =>
          'dca5b1d70001${size.toRadixString(16).padLeft(2, '0')}'
          '0805000a85c260c014003f000000000000000044440400'
          '$sizes$headers${streams}00';
      test('bytes, with offset 4 then the third and second recent', () {
        // abcd, 4 bytes from 4 back, 4 from 2 back, 4 from 4 back, z.
        final input = frame(
            18, '0000040605', '020202020111', '04000000130002000100616263647a');
        expect(
          openzl.decode(fromHex(input)),
          'abcdabcdcdcdcdcdz'.codeUnits,
        );
      });
      test('extra literal and match lengths on bytes', () {
        // 15 + 5 literals, then 4 + 15 + 5 bytes from 20 back.
        final literals = [for (var i = 0; i < 20; i++) 65 + i];
        final input = frame(
          45,
          '0404040214',
          '02020202012c',
          '050000000500000014000000ff03'
              '${literals.map((b) => b.toRadixString(16)).join()}',
        );
        expect(openzl.decode(fromHex(input)), [
          ...literals,
          ...literals,
          ...literals.take(4),
        ]);
      });
      test('capacity past the block, up to the frame', () {
        // A block of 6 bytes from room for 100 records, then 200 stored.
        final input = fromHex(
          'dca5b1d70001cf010805000a85c260c014003f0000000000000000444404000000'
          '000006020202020264010203040506'
          '0101c801${'ab' * 200}00',
        );
        expect(openzl.decode(input),
            [1, 2, 3, 4, 5, 6, ...List.filled(200, 0xab)]);
      });
      test('literals only, unread offsets ignored', () {
        for (final (sizes, streams) in [
          ('0000000006', '010203040506'),
          ('0000040006', '09000000010203040506'),
        ]) {
          final input = frame(7, sizes, '020202020203', streams);
          expect(openzl.decode(fromHex(input)), [1, 2, 3, 4, 5, 6]);
        }
      });
    });
    test('a repeated word is a constant stride of zero', () {
      // Built from wire_format.h: a struct of the word's width, repeated
      // as a constant, then delta from the first word over a zero stride.
      // Verified by the C decoder. 4098 bytes rule out 32-bit words.
      for (final (input, frame) in [
        (
          '01020304' * 16384,
          'dca5b1d7000181800406010086162290000b000103000000000404ff7f'
              '010203040000000000',
        ),
        (
          '0102' * 2049,
          'dca5b1d70001832006010086162290000b00010100000000020280100102000000',
        ),
      ]) {
        const codec = OpenZLCodec(checksum: false);
        expect(codec.encode(fromHex(input)), fromHex(frame));
        expect(codec.decode(fromHex(frame)), fromHex(input));
      }
    });
    test('little-endian numeric conversion', () {
      // Two LE16 words with numeric to serial and serial to numeric nodes.
      expect(
        openzl.decode(
          fromHex('dca5b1d70001050301008a04010000000004010102030400'),
        ),
        [1, 2, 3, 4],
      );
    });
    test('OpenZL bitpack specification example, width two', () {
      // src/openzl/codecs/bitpack/spec.md, with serial-to-numeric conversion.
      final frame = fromHex('dca5b1d70001110301009c0401000000000342fad8dc00');
      expect(openzl.decode(frame), fromHex('02000700030004000500010007000600'));
    });
  });

  group('OpenZL round trip', () {
    for (final graph in OpenZLGraph.values) {
      test('$graph lengths, byte offsets and checksums', () {
        final random = Random(97);
        final sizes = [
          0,
          1,
          4,
          12,
          13,
          15,
          16,
          31,
          63,
          126,
          127,
          128,
          255,
          256,
          1024,
          65536,
          131080,
        ];
        for (final n in sizes) {
          if ((graph == OpenZLGraph.delta32 ||
                  graph == OpenZLGraph.transpose) &&
              n % 4 != 0) {
            continue;
          }
          final offset = n % 7 + 1;
          final src = Uint8List(n + offset);
          for (var i = offset; i < src.length; i++) {
            src[i] = random.nextInt(1 << (n % 8 + 1));
          }
          final input = Uint8List.sublistView(src, offset);
          final codec = OpenZLCodec(graph: graph, checksum: n % 3 != 0);
          final frame = codec.encode(input);
          final copy = Uint8List(frame.length + offset)..setAll(offset, frame);
          expect(
            codec.decode(Uint8List.sublistView(copy, offset)),
            input,
            reason: 'length $n',
          );
          if (graph == OpenZLGraph.auto) {
            expect(
              frame.length,
              lessThanOrEqualTo(
                OpenZLCodec(
                  graph: OpenZLGraph.store,
                  checksum: codec.checksum,
                ).encode(input).length,
              ),
            );
          }
        }
      });
    }
    test('mixed blocks and checksum boundaries', () {
      final input = Uint8List((1 << 20) + 65536 + 23)
        ..fillRange(0, 1 << 20, 55);
      for (var i = 1 << 20; i < input.length; i++) {
        input[i] = (i % 251);
      }
      final frame = openzl.encode(input);
      expect(frame.length, lessThan(1024));
      expect(openzl.decode(frame), input);
    });
    test('records never straddle blocks', () {
      const codec = OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3);
      final input = Uint8List(3 * 350000);
      for (var i = 0; i < input.length; i += 3) {
        input[i] = i & 255;
        input[i + 1] = 21;
      }
      final frame = codec.encode(input);
      expect(frame.length, lessThan(5000));
      expect(codec.decode(frame), input);
    });
    test('wide ZigZag deltas across all bit lengths', () {
      const codec = OpenZLCodec(graph: OpenZLGraph.delta32);
      for (var b = 0; b < 32; b++) {
        final input = Uint8List(132);
        final view = ByteData.sublistView(input);
        var x = 0xffffffff;
        for (var i = 0; i < input.length; i += 4) {
          view.setUint32(i, x, Endian.little);
          x = (x - (1 << b)) & 0xffffffff;
        }
        expect(codec.decode(codec.encode(input)), input);
      }
    });
    test('constant increments and wrapping byte values', () {
      for (final width in [1, 2, 4]) {
        final data = Uint8List(4096 * width);
        for (var i = 0; i < data.length; i += width) {
          final x = (i ~/ width) * 3;
          data[i] = x & 255;
          if (width > 1) data[i + 1] = (x >>> 8) & 255;
        }
        final compressed = openzl.encode(data);
        expect(compressed.length, lessThan(64));
        expect(openzl.decode(compressed), data);
      }
    });
    test('a stride can change just after sampling or at the last word', () {
      for (final width in [1, 2, 4]) {
        for (final change in [33, 256]) {
          final input = Uint8List(257 * width);
          for (var i = 0; i < 257; i++) {
            final value = i < change ? i : i + 7;
            for (var j = 0; j < width; j++) {
              input[i * width + j] = (value >>> (8 * j)) & 255;
            }
          }
          expect(openzl.decode(openzl.encode(input)), input);
        }
      }
    });
    test('LZ4 long matches, literal extensions and long distances', () {
      final random = Random(345);
      final input = Uint8List.fromList(
        List.generate(8000, (_) => random.nextInt(256)),
      );
      const codec = OpenZLCodec(graph: OpenZLGraph.lz4);
      final src = Uint8List.fromList([...input, ...input, ...input, ...input]);
      final frame = codec.encode(src);
      expect(frame.length, lessThan(src.length ~/ 2));
      expect(codec.decode(frame), src);
    });
    test('one frame per stream, split at every byte', () async {
      final input = utf8.encode('streams with unicode Ω' * 32);
      final packed = await Stream<List<int>>.fromIterable([
        input.sublist(0, 5),
        input.sublist(5),
      ]).transform(openzl.encoder).single;
      final stream = Stream<List<int>>.fromIterable(packed.map((v) => [v]));
      expect(await stream.transform(openzl.decoder).single, input);
    });
    test('a last slice ends a chunked conversion', () {
      final input = utf8.encode('last slice ' * 10);
      final chunks = <List<int>>[];
      openzl.encoder.startChunkedConversion(
        ChunkedConversionSink<List<int>>.withCallback(chunks.addAll),
      )
        ..add(input.sublist(0, 4))
        ..addSlice(input, 4, input.length, true)
        ..close(); // Already closed: nothing more is sent.
      expect(chunks, [openzl.encode(input)]);
    });
    test('Zstandard output keeps no decoder slack', () {
      // The C encoder's 120-byte Zstandard frame. The Zstandard decoder
      // leaves a block of slack after its output; keeping it would hold
      // 128 KiB for every small block. Outputs keep at most their own size.
      final (_, _, _, raw, encoded, _) = openzlVectors.firstWhere(
        (v) => v.$1 == 4 && v.$2 == 28,
      );
      final decoded = openzl.decode(fromHex(encoded));
      expect(decoded, fromHex(raw));
      expect(decoded.buffer.lengthInBytes, lessThanOrEqualTo(240));
    });
    test('Zstandard with an 8-byte size and a content checksum', () {
      // One Zstandard transform writing 'A'. Its frame header (e4) declares
      // the size in 8 bytes and a checksum, the low 32 bits of XXH64('A').
      // The C decoder returns 41, and rejects the frame if the checksum
      // changes.
      final frame = fromHex(
        'dca5b1d700010202010016000000001201e4010000000000000009000041'
        '84b695d000',
      );
      expect(openzl.decode(frame), fromHex('41'));
    });
    test('stored output owns its data', () {
      final input = <int>[1, 2, 3];
      final encoded = openzl.encode(input);
      final decoded = openzl.decode(encoded);
      encoded.fillRange(0, encoded.length, 0);
      expect(decoded, input);
    });
  });

  group('Automatic plans', () {
    // The transforms the automatic graph picks, in decoder order, for
    // [input]; checks that it round-trips.
    List<int> plan(Uint8List input) {
      expect(openzl.decode(openzl.encode(input)), input);
      return [
        for (final (id, _) in choosePlan(input, OpenZLGraph.auto, 4).nodes) id,
      ];
    }

    // On dart2js a whole double is an int, so the caller says which it is.
    Uint8List words(int count, int width, num Function(int) value,
        {bool float = false}) {
      final out = Uint8List(count * width);
      final view = ByteData.sublistView(out);
      for (var i = 0; i < count; i++) {
        final v = value(i);
        switch ((width, float)) {
          case (1, _):
            out[i] = v.toInt();
          case (4, false):
            view.setUint32(4 * i, v.toInt(), Endian.little);
          case (4, true):
            view.setFloat32(4 * i, v.toDouble(), Endian.little);
          case (_, true):
            view.setFloat64(8 * i, v.toDouble(), Endian.little);
          case (_, false):
            // dart2js has no setInt64; values stay below 2^53.
            final hi = (v / 4294967296).floor();
            view.setUint32(8 * i, (v - hi * 4294967296).toInt(), Endian.little);
            view.setInt32(8 * i + 4, hi, Endian.little);
        }
      }
      return out;
    }

    const packed = [TransformId.delta, TransformId.toNum];
    test('byte deltas of a symmetric range stay ZigZag', () {
      final random = Random(1);
      var x = 0;
      final input = words(999, 1, (_) => x = (x + random.nextInt(7) - 3) & 255);
      expect(
          plan(input), [TransformId.packInts, TransformId.zigzag, ...packed]);
    });
    test('biased 32-bit deltas are range packed', () {
      final random = Random(2);
      var x = 0;
      final input = words(1000, 4, (_) => x += 1000 + random.nextInt(100));
      // The smallest delta, 1000, is subtracted.
      final nodes = choosePlan(input, OpenZLGraph.auto, 4).nodes;
      expect(nodes[1].$2, [4, 232, 3, 0, 0]);
      expect(plan(input),
          [TransformId.packInts, TransformId.rangePack, ...packed]);
    });
    test('64-bit deltas are range packed or a stride', () {
      final random = Random(3);
      var t = 1765880000000000;
      final input = words(1000, 8, (_) => t += 1000000 + random.nextInt(50000));
      final stride = words(1000, 8, (i) => i * -24);
      expect(plan(input),
          [TransformId.packInts, TransformId.rangePack, ...packed]);
      expect(choosePlan(input, OpenZLGraph.auto, 4).nodes[1].$2[0], 8);
      expect(plan(stride), [
        TransformId.fromStruct,
        TransformId.constantFixed,
        TransformId.numToStruct,
        ...packed,
      ]);
    });
    test('text past the sample goes to Zstandard', () {
      final random = Random(4);
      const vocabulary = ['openzl ', 'frame ', 'graph ', 'block\n', 'lz4 '];
      final text = StringBuffer();
      while (text.length < 20000) {
        text.write(vocabulary[random.nextInt(vocabulary.length)]);
      }
      expect(plan(Uint8List.fromList(text.toString().codeUnits)),
          [TransformId.zstd]);
    });
    test('higher levels write smaller Zstandard frames', () {
      final random = Random(6);
      final text = StringBuffer();
      while (text.length < 40000) {
        text.write('${random.nextInt(5000)} item${random.nextInt(300)}\n');
      }
      final input = Uint8List.fromList(text.toString().codeUnits);
      for (final graph in [OpenZLGraph.auto, OpenZLGraph.zstd]) {
        final sizes = <int>[];
        for (final level in [1, 3, 19]) {
          final codec = OpenZLCodec(graph: graph, level: level);
          final frame = codec.encode(input);
          expect(codec.decode(frame), input);
          sizes.add(frame.length);
        }
        expect(OpenZLCodec(graph: graph).encode(input).length, sizes[1]);
        expect(sizes[2], lessThan(sizes[1]));
      }
      // transpose passes the level to the auto plan of its columns.
      final records = Uint8List(40000);
      records.setRange(0, records.length, input);
      final sizes = [
        for (final level in [3, 19])
          OpenZLCodec(graph: OpenZLGraph.transpose, level: level)
              .encode(records)
              .length,
      ];
      expect(sizes[1], lessThan(sizes[0]));
    });
    test('integers reshaped for Zstandard', () {
      final random = Random(5);
      var x = 20.0, y = 100.0;
      const transposed = [
        TransformId.zstd,
        TransformId.fromStruct,
        TransformId.transpose,
      ];
      const deltas = [TransformId.zigzag, ...packed];
      // Few distinct codes.
      final codes =
          words(2000, 4, (_) => const [0, 0, 1, 3, 404][random.nextInt(5)]);
      expect(plan(codes), [...transposed, TransformId.toStruct]);
      // A float32 walk in steps of 0.01.
      final floats = words(5000, 4, float: true, (_) {
        x += (random.nextDouble() - 0.5) * 0.1;
        return (x * 100).round() / 100;
      });
      expect(plan(floats), [TransformId.zstd, TransformId.fromNum, ...deltas]);
      // A float64 walk.
      final doubles = words(
          2048,
          8,
          float: true,
          (_) => y *= 1 + (random.nextDouble() - 0.5) * 0.002);
      expect(
          plan(doubles), [...transposed, TransformId.numToStruct, ...deltas]);
    });
  });
}
