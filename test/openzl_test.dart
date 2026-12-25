// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';
import 'package:openzl/src/algorithms/delta.dart';
import 'package:openzl/src/algorithms/fse.dart';
import 'package:openzl/src/algorithms/huffman.dart';
import 'package:openzl/src/algorithms/tokenize.dart';
import 'package:openzl/src/algorithms/transpose.dart';
import 'package:openzl/src/core/checksum.dart';
import 'package:openzl/src/core/format.dart';
import 'package:openzl/src/core/limits.dart';
import 'package:openzl/src/core/parallel_web.dart' as web;
import 'package:openzl/src/encoding/backend.dart';
import 'package:openzl/src/encoding/entropy.dart';
import 'package:openzl/src/encoding/layout.dart';
import 'package:openzl/src/encoding/plan.dart';
import 'package:openzl/src/encoding/select.dart';
import 'package:openzl/src/encoding/tokens.dart';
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
    test('transpose split into a stream per byte position', () {
      // 32 records of 'a' and a counter from '0': a transpose split
      // (standard transform 30) of a constant and of byte deltas. Verified
      // by the C decoder.
      final input = [
        for (var i = 0; i < 32; i++) ...[0x61, 0x30 + i]
      ];
      const codec = OpenZLCodec(
        graph: OpenZLGraph.transpose,
        recordWidth: 2,
        checksum: false,
      );
      final frame = codec.encode(input);
      expect(
        frame,
        fromHex(
          'dca5b1d70001410902008616229060790a2b0000000000000000110001010'
          '11f3020016100',
        ),
      );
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
                  graph == OpenZLGraph.transpose ||
                  graph == OpenZLGraph.fields) &&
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

  group('Parallel encoding', () {
    // Blocks of 1 MiB that differ: a counter, zeros, noise and a short rest.
    Uint8List blocks(int length) {
      final random = Random(33), out = Uint8List(length);
      final words = ByteData.sublistView(out);
      for (var i = 0; i + 4 <= min(length, 1 << 20); i += 4) {
        words.setUint32(i, 1000 + 3 * i, Endian.little);
      }
      for (var i = 2 << 20; i < length; i++) {
        out[i] = random.nextInt(256);
      }
      return out;
    }

    test('writes the frame that encode writes', () async {
      for (final length in [0, 1, 1 << 20, (1 << 20) + 1, (3 << 20) + 77]) {
        final input = blocks(length);
        final frame = openzl.encode(input);
        expect(await openzl.encodeParallel(input), frame);
        for (final isolates in [1, 3, 9]) {
          expect(
            await openzl.encodeParallel(input, isolates: isolates),
            frame,
            reason: '$length bytes in $isolates isolates',
          );
        }
      }
    });
    test('takes every option of the codec', () async {
      final input = blocks(3 * 500000);
      for (final codec in const [
        OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3),
        OpenZLCodec(graph: OpenZLGraph.fields, fields: [4, 1, 5]),
        OpenZLCodec(graph: OpenZLGraph.zstd, level: 5, checksum: false),
      ]) {
        final frame = await codec.encodeParallel(input, isolates: 2);
        expect(frame, codec.encode(input));
      }
    });
    test('takes views and plain lists, and copies them at once', () async {
      final input = blocks((1 << 20) + 9);
      final frame = openzl.encode(Uint8List.sublistView(input, 5));
      final view = openzl.encodeParallel(Uint8List.sublistView(input, 5));
      final list = openzl.encodeParallel(input.sublist(5).toList());
      input.fillRange(0, input.length, 7);
      expect(await view, frame);
      expect(await list, frame);
    });
    test('reports the errors of encode through its future', () async {
      const strict = OpenZLCodec(maxInputSize: 1),
          high = OpenZLCodec(level: 23);
      final errors = <String, Future<Uint8List> Function()>{
        'Invalid argument(s): Expected 1 isolate or more': () =>
            openzl.encodeParallel([1], isolates: 0),
        'Invalid argument (input[1]): Expected a byte: 256': () =>
            openzl.encodeParallel([1, 256]),
        'Invalid argument(s): Input exceeds limit': () =>
            strict.encodeParallel([1, 2]),
        'Invalid argument(s): Expected a level of 1 to 22': () =>
            high.encodeParallel([1]),
      };
      for (final MapEntry(key: message, value: encode) in errors.entries) {
        await expectLater(encode(), throwsWith<ArgumentError>(message));
      }
    });
    test('without isolates, other events run between the blocks', () async {
      final events = <String>[];
      final src = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7]);
      final result = web.convertBlocks(src, 3, 4, (block) {
        events.add('$block');
        Timer.run(() => events.add('event'));
        return block;
      });
      src.fillRange(0, 7, 0);
      expect(await result, [
        [1, 2, 3],
        [4, 5, 6],
        [7],
      ]);
      expect(events, ['[1, 2, 3]', 'event', '[4, 5, 6]', 'event', '[7]']);
      // An empty input is one empty block.
      expect(await web.convertBlocks(Uint8List(0), 3, 4, (b) => b), [isEmpty]);
    });
  });

  group('Automatic plans', () {
    // The transforms the automatic graph picks, in decoder order, a join
    // first, for [input]; checks that it round-trips.
    List<int> plan(Uint8List input) {
      expect(openzl.decode(openzl.encode(input)), input);
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      return [
        if (chosen.join case (final id, _)) id,
        for (final (id, _) in chosen.nodes) id,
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
    test('repeats past the sample send a block to Zstandard', () {
      // Noise as long as the sample, then text: the start promises nothing,
      // but LZ4 gains on the whole block.
      final random = Random(9);
      final noise = [for (var i = 0; i < 16384; i++) random.nextInt(256)];
      final text = StringBuffer();
      while (text.length < 60000) {
        text.write('${random.nextInt(5000)} item${random.nextInt(300)}\n');
      }
      final input =
          Uint8List.fromList([...noise, ...text.toString().codeUnits]);
      expect(plan(input), [TransformId.zstd]);
      // Without what LZ4 takes for the block, the sample decides.
      Plan columns(Uint8List data, int nodes) => autoColumnPlan(data, nodes, 3);
      final lz4 = choosePlan(input, OpenZLGraph.lz4, 4).size;
      Plan? reshaped(int? lz4, [int? Function()? rival]) =>
          reshapePlan(input, 60000, 64, 3, columns,
              integers: false, lz4: lz4, rival: rival);
      expect(reshaped(lz4)?.nodes.single.$1, TransformId.zstd);
      expect(reshaped(null), isNull);
      // A smaller plan rules Zstandard out, but is made only if LZ4 speaks
      // for Zstandard.
      expect(reshaped(lz4, () => 20000), isNull);
      expect(reshaped(lz4, () => 59000)?.nodes.single.$1, TransformId.zstd);
      expect(reshaped(lz4, () => null)?.nodes.single.$1, TransformId.zstd);
      expect(reshaped(null, () => fail('not needed')), isNull);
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
    test('above level 3 a split need not win its sample by a sixteenth', () {
      // Codes of 300 values. At level 12, Zstandard comes close to splitting
      // their indices on the first 16 KiB, but not on the whole block.
      final random = Random(1);
      final values = [
        for (var i = 0; i < 300; i++) random.nextInt(0x100000000)
      ];
      final codes = words(16384, 4, (_) => values[random.nextInt(300)]);
      final chosen = choosePlan(codes, OpenZLGraph.auto, 4, 12);
      expect(chosen.size, choosePlan(codes, OpenZLGraph.auto, 4).size);
      expect(openzl.decode(const OpenZLCodec(level: 12).encode(codes)), codes);
    });
    test('above level 3 tokens win by any lead', () {
      // Lines of numbers, one in 20 of them again: Zstandard takes a
      // fifteenth more than the tokens at level 6.
      final random = Random(3), rows = <String>[], text = StringBuffer();
      var time = 1781000000;
      while (text.length < 40000) {
        if (rows.isNotEmpty && random.nextInt(100) < 5) {
          rows.add(rows[random.nextInt(rows.length)]);
        } else {
          time += random.nextInt(9);
          final tenths = random.nextInt(900);
          rows.add('${rows.length},$time,${tenths ~/ 10}.${tenths % 10}\n');
        }
        text.write(rows.last);
      }
      final input = Uint8List.fromList(text.toString().codeUnits);
      final chosen = choosePlan(input, OpenZLGraph.auto, 4, 6);
      expect(chosen.join?.$1, TransformId.tokenizeNumeric);
      expect(chosen.size,
          lessThan(choosePlan(input, OpenZLGraph.zstd, 4, 6).size));
      expect(openzl.decode(const OpenZLCodec(level: 6).encode(input)), input);
    });
    test('Zstandard may lose to tokens on its sample and win the block', () {
      // Words of three-byte letters, which come back far apart: at level 9,
      // a tenth less than tokens on the whole block.
      final random = Random(1), out = BytesBuilder();
      final vocabulary = [
        for (var i = 0; i < 1000; i++)
          [
            for (var k = 2 + random.nextInt(6); k > 0; k--) ...[
              0xe0,
              0xa4 + random.nextInt(2),
              0x80 + random.nextInt(32)
            ],
            32,
          ]
      ];
      while (out.length < 40000) {
        out.add(vocabulary[random.nextInt(1000)]);
      }
      final input = out.takeBytes();
      final chosen = choosePlan(input, OpenZLGraph.auto, 4, 9);
      expect(chosen.join, isNull);
      expect(chosen.nodes.single.$1, TransformId.zstd);
    });
    test('integers reshaped for Zstandard or split', () {
      final random = Random(5);
      var x = 20.0, y = 100.0;
      const deltas = [TransformId.zigzag, ...packed];
      // A random low byte above few distinct codes: each byte position in a
      // stream of its own.
      final codes = words(
          2000,
          4,
          (_) =>
              random.nextInt(256) |
              const [0, 0, 1, 3, 4][random.nextInt(5)] << 8);
      expect(plan(codes), [TransformId.transposeSplit4, TransformId.toStruct]);
      // A float32 walk in steps of 0.001.
      final floats = words(5000, 4, float: true, (_) {
        x += (random.nextDouble() - 0.5) * 0.1;
        return (x * 1000).round() / 1000;
      });
      expect(plan(floats), [TransformId.zstd, TransformId.fromNum, ...deltas]);
      // A float64 walk: the bytes of its deltas in a stream each.
      final doubles = words(
          2048,
          8,
          float: true,
          (_) => y *= 1 + (random.nextDouble() - 0.5) * 0.002);
      expect(plan(doubles), [
        TransformId.transposeSplit8,
        TransformId.numToStruct,
        ...deltas,
      ]);
    });
    test('integers that differ widely are split by byte position', () {
      final random = Random(7);
      double normal() =>
          sqrt(-2 * log(1 - random.nextDouble())) *
          cos(2 * pi * random.nextDouble());
      // Weights of a model: random signs and fractions, few exponents.
      final weights = words(8192, 4, float: true, (_) => normal() * 0.02);
      expect(numericWidth(weights), 0);
      expect(columnWidth(weights, weights.length), 4);
      expect(
          plan(weights), [TransformId.transposeSplit4, TransformId.toStruct]);
      // As doubles, the exponents fill two of every eight bytes.
      final doubles = words(4096, 8, float: true, (_) => normal() * 0.02);
      expect(columnWidth(doubles, doubles.length), 8);
      expect(
          plan(doubles), [TransformId.transposeSplit8, TransformId.toStruct]);
      // Random bytes have no column worth a split.
      final noise = Uint8List.fromList(
          [for (var i = 0; i < 16384; i++) random.nextInt(256)]);
      expect(columnWidth(noise, noise.length - noise.length ~/ 16), 0);
      expect(plan(noise), isEmpty);
    });
    test('a split that wins the sample is checked on the whole block', () {
      // Past the first 16 KiB, the codes still split.
      final random = Random(12);
      final codes = words(
          5000,
          4,
          (_) =>
              random.nextInt(256) |
              const [0, 0, 1, 3, 4][random.nextInt(5)] << 8);
      expect(plan(codes), [TransformId.transposeSplit4, TransformId.toStruct]);
      // A float32 walk splits better on its first 16 KiB, but Zstandard
      // does better on all 64 KB.
      final walk = Random(5);
      var x = 20.0;
      final floats = words(16000, 4, float: true, (_) {
        x += (walk.nextDouble() - 0.5) * 0.1;
        return (x * 100).round() / 100;
      });
      Plan columns(Uint8List data, int nodes) => autoColumnPlan(data, nodes, 3);
      final head = Uint8List.sublistView(floats, 0, 16384);
      final split = reshapePlan(head, head.length, 64, 3, columns)!;
      expect(split.join?.$1, TransformId.transposeSplit4);
      // A bound below a sixteenth less keeps only smaller plans.
      Plan? bounded(int below) =>
          reshapePlan(head, head.length, 64, 3, columns, below: below);
      expect(bounded(split.size + 1)?.size, split.size);
      expect(bounded(split.size), isNull);
      final chosen = reshapePlan(floats, floats.length, 64, 3, columns)!;
      expect(chosen.join, isNull);
      expect(chosen.nodes.first.$1, TransformId.zstd);
    });
    test('integers of few values are tokenized', () {
      final random = Random(5);
      // Few distinct codes: the sorted codes, stored, then their indices.
      final codes =
          words(2000, 4, (_) => const [0, 0, 1, 3, 404][random.nextInt(5)]);
      expect(plan(codes), [TransformId.tokenizeNumeric, TransformId.toNum]);
      final chosen = choosePlan(codes, OpenZLGraph.auto, 4);
      final [alphabet, indices] = chosen.inputs;
      expect(alphabet.data, words(4, 4, (i) => const [0, 1, 3, 404][i]));
      // Both streams become integers: of 4 bytes, then of 1.
      expect(alphabet.nodes.single.$1, TransformId.fromNum);
      expect(alphabet.nodes.single.$2, [2]);
      expect(indices.nodes.last.$1, TransformId.fromNum);
      expect(indices.nodes.last.$2, [0]);
      // A float32 walk in steps of 0.01 visits few values, more than 256:
      // its indices take two bytes, and small steps.
      var x = 20.0;
      final floats = words(16000, 4, float: true, (_) {
        x += (random.nextDouble() - 0.5) * 0.1;
        return (x * 100).round() / 100;
      });
      expect(plan(floats), [TransformId.tokenizeNumeric, TransformId.toNum]);
      final walk = choosePlan(floats, OpenZLGraph.auto, 4);
      expect(walk.inputs.last.nodes.last.$2, [1]);
      expect(walk.size * 2,
          lessThan(choosePlan(floats, OpenZLGraph.zstd, 4).size));
      // Text does not save a sixteenth.
      final text = Uint8List.fromList(
          List.generate(8192, (i) => 'tokens '.codeUnitAt(i % 7)));
      expect(plan(text).first, isNot(TransformId.tokenizeNumeric));
    });
    test('bytes of uneven frequencies are Huffman coded', () {
      final random = Random(7);
      // Mostly four values, sometimes any of 64: about 3.7 bits a byte.
      final input = Uint8List.fromList([
        for (var i = 0; i < 8192; i++)
          random.nextInt(4) == 0 ? random.nextInt(64) : random.nextInt(4),
      ]);
      expect(plan(input), [TransformId.huffman]);
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      // Bit-packed weights, then the codes.
      expect([for (final p in chosen.inputs) p.nodes.length], [1, 0]);
      expect(chosen.inputs.first.nodes.single.$1, TransformId.packInts);
      expect(chosen.size, lessThan(8192 * 4 ~/ 8));
      // Records of one byte: the transposition follows the Huffman codes.
      final codec = OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 1);
      expect(codec.decode(codec.encode(input)), input);
      final records = choosePlan(input, OpenZLGraph.transpose, 1);
      expect(records.join?.$1, TransformId.huffman);
      expect([
        for (final (id, _) in records.nodes) id
      ], [
        TransformId.fromStruct,
        TransformId.transpose,
        TransformId.toStruct,
      ]);
    });
    test('bytes of skewed frequencies are FSE coded', () {
      final random = Random(1);
      // Mostly zeros: about half a bit a byte, where Huffman takes one.
      final input = Uint8List.fromList([
        for (var i = 0; i < 8192; i++)
          random.nextInt(16) == 0 ? random.nextInt(16) : 0,
      ]);
      final chosen = choosePlan(input, OpenZLGraph.auto, 1);
      // Four states from 1000 bytes, and the size.
      expect(chosen.join?.$1, TransformId.fse);
      expect(chosen.join?.$2, [4, 0, 32]);
      // Zstandard's normalized counts, then the bits.
      expect([for (final p in chosen.inputs) p.nodes.length], [1, 0]);
      expect(chosen.inputs.first.nodes.single.$1, TransformId.fseCounts);
      expect(chosen.size, lessThan(8192 ~/ 8));
      // The bytes, and at most 256 counts of two bytes.
      expect(chosen.work(8192), (8192 + 4096) + (512 + 4096));
      final codec = OpenZLCodec();
      expect(codec.decode(codec.encode(input)), input);
    });
    test('smooth bytes are coded as their differences', () {
      expect(
          byteDeltas(Uint8List.fromList([5, 7, 4, 255, 1])), [2, 253, 251, 2]);
      final random = Random(27);
      // Steps of -2 to 2: 2.3 bits each, where packing them takes 3.
      var x = 128;
      final input = Uint8List.fromList([
        for (var i = 0; i < 20000; i++) x = (x + random.nextInt(5) - 2) & 255,
      ]);
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      expect(chosen.join?.$1, anyOf(TransformId.huffman, TransformId.fse));
      expect([
        for (final (id, _) in chosen.nodes) id
      ], [
        TransformId.fromNum,
        TransformId.delta,
        TransformId.toNum,
      ]);
      // The first byte, which the differences start from.
      expect(chosen.nodes[1].$2, [input.first]);
      expect(chosen.transforms, steppedNodes);
      expect(chosen.size, lessThan(20000 * 2.6 / 8));
      expect(openzl.decode(openzl.encode(input)), input);
      // The plan must be smaller than its budget, with room for headers.
      expect(steppedPlan(input, chosen.size + 32)?.size, chosen.size);
      expect(steppedPlan(input, chosen.size), isNull);
      // Uneven bytes in random order: their differences are less so.
      final uneven = Uint8List.fromList([
        for (var i = 0; i < 8192; i++)
          random.nextInt(4) == 0 ? random.nextInt(64) : random.nextInt(4),
      ]);
      expect(steppedPlan(uneven, 8192 * 4 ~/ 8), isNull);
    });
    test('splits stay within the work limit of a frame', () {
      // Each transform that writes is charged its bytes plus 4 KiB.
      const zigzag = (TransformId.zigzag, <int>[]);
      expect(Plan(Uint8List(9), [zigzag, (TransformId.toNum, [])]).work(100),
          100 + 4096);
      Plan deep(Uint8List column, int nodes) =>
          Plan(column, List.filled(nodes, zigzag));
      // 32 columns of 2 KiB, with one transform each, then the split: 33
      // charges. With eight transforms a column, they would pass the limit.
      final transposed = Uint8List(64 << 10);
      final split = columnPlan(transposed, 32, deep, 1)!;
      expect(split.work(transposed.length), 33 * 4096 + 2 * transposed.length);
      expect(columnPlan(transposed, 32, deep, 8), isNull);
      // Fields share the output as their widths share each record.
      final fields = Plan.join(
        (TransformId.splitByStruct, const []),
        [deep(Uint8List(1), 1), deep(Uint8List(3), 1)],
        const [],
        const [1, 3],
      );
      expect(fields.work(400), (400 + 4096) + (100 + 4096) + (300 + 4096));
      expect(fields.then(const []).widths, [1, 3]);
      // A Huffman plan also pays for its table and weights.
      final random = Random(10);
      final skewed = Uint8List.fromList([
        for (var i = 0; i < 8192; i++)
          random.nextInt(4) == 0 ? random.nextInt(64) : random.nextInt(4),
      ]);
      final huffman = choosePlan(skewed, OpenZLGraph.auto, 1);
      expect(huffman.join?.$1, TransformId.huffman);
      // The bytes, a table of 2^12 entries at most, and 256 weights at most.
      expect(huffman.work(8192), (8192 + 4096) + (4096 + 4096) + (256 + 4096));
      // Small blocks of many columns decode within the limit.
      for (final width in [16, 32]) {
        var x = 0;
        final records = words(512, 8, (_) => x += random.nextInt(201) - 100);
        final codec =
            OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: width);
        expect(codec.decode(codec.encode(records)), records);
      }
    });
    test('transpose splits records into a stream per byte', () {
      final random = Random(8);
      for (final width in [2, 3, 16]) {
        // A counter, then fields of a few small values.
        final records = Uint8List(width * 4000);
        for (var i = 0; i < records.length; i++) {
          records[i] = i % width == 0
              ? i ~/ width
              : const [0, 0, 1, 7][random.nextInt(4)];
        }
        final codec =
            OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: width);
        expect(codec.decode(codec.encode(records)), records);
        final chosen = choosePlan(records, OpenZLGraph.transpose, width);
        expect(
          chosen.join?.$1,
          width == 2 ? TransformId.transposeSplit2 : TransformId.transposeSplit,
        );
        expect(chosen.inputs, hasLength(width));
      }
    });
  });

  group('Tokenize', () {
    // Little-endian integers of [width] bytes; 8-byte ones as (low, high)
    // pairs of 32-bit words.
    Uint8List ints(List<int> values, int width) {
      final out = Uint8List(values.length * width);
      final view = ByteData.sublistView(out);
      for (var i = 0; i < values.length; i++) {
        switch (width) {
          case 1:
            out[i] = values[i];
          case 2:
            view.setUint16(2 * i, values[i], Endian.little);
          default:
            view.setUint32(4 * i, values[i], Endian.little);
        }
      }
      return out;
    }

    test('integers become their sorted values and an index each', () {
      // Values sort as unsigned numbers.
      final t2 =
          tokenizeInts(ints([300, 7, 300, 65535, 7, 7, 1000, 300], 2), 2, 8)!;
      expect(t2.alphabet, ints([7, 300, 1000, 65535], 2));
      expect(t2.indices, [1, 0, 1, 3, 0, 0, 2, 1]);
      expect(t2.indexWidth, 1);
      final t4 = tokenizeInts(
          ints([0x80000000, 5, 0x80000000, 5, 0xffffffff, 9], 4), 4, 6)!;
      expect(t4.alphabet, ints([5, 9, 0x80000000, 0xffffffff], 4));
      expect(t4.indices, [2, 0, 2, 0, 3, 1]);
      // (low, high) words: 2, then 2^32 + 0xffffffff, then 2^63 + 1.
      final t8 = tokenizeInts(
          ints([1, 0x80000000, 2, 0, 0xffffffff, 1, 2, 0], 4), 8, 4)!;
      expect(t8.alphabet, ints([2, 0, 0xffffffff, 1, 1, 0x80000000], 4));
      expect(t8.indices, [2, 0, 1, 0]);
      for (final (t, width) in [(t2, 2), (t4, 4), (t8, 8)]) {
        expect(
          untokenize(t.alphabet, width, t.indices, t.indexWidth),
          switch (width) {
            2 => ints([300, 7, 300, 65535, 7, 7, 1000, 300], 2),
            4 => ints([0x80000000, 5, 0x80000000, 5, 0xffffffff, 9], 4),
            _ => ints([1, 0x80000000, 2, 0, 0xffffffff, 1, 2, 0], 4),
          },
        );
      }
    });
    test('more than 256 values take 2-byte indices', () {
      // 3000 values, four times each: the table grows twice.
      final values = [
        for (var round = 0; round < 4; round++)
          for (var i = 0; i < 3000; i++) (i * 2654435761 + round) % 3000,
      ];
      final input = ints([for (final v in values) v * 1000003], 4);
      final t = tokenizeInts(input, 4, 3000)!;
      expect(t.indexWidth, 2);
      expect(t.alphabet, ints([for (var v = 0; v < 3000; v++) v * 1000003], 4));
      expect(t.indices, ints(values, 2));
      expect(untokenize(t.alphabet, 4, t.indices, 2), input);
    });
    test('too many or too dense values are not tokenized', () {
      final input = ints([for (var i = 0; i < 40; i++) i % 5 * 1000], 4);
      expect(tokenizeInts(input, 4, 5), isNotNull);
      expect(tokenizeInts(input, 4, 4), isNull);
      // 100 values from 0 to 99 fill their range: a range pack stores them.
      final dense = ints([for (var i = 0; i < 300; i++) i % 100], 4);
      expect(tokenizeInts(dense, 4, 100), isNull);
      // 90 of 0 to 100 do not fill nine tenths.
      final sparse = ints(
          [for (var i = 0; i < 300; i++) i % 90 + (i % 90 >= 45 ? 11 : 0)], 4);
      expect(tokenizeInts(sparse, 4, 100)?.alphabet.length, 360);
    });
    test('a sample promises the bits of indices or of their steps', () {
      // 0 to 3 in turn: two bits an index, but steps of +1, and of -3 to
      // start again, take about one.
      final cycle = ints([for (var i = 0; i < 16; i++) i % 4], 4);
      final found = tokenBits(cycle, 4)!;
      expect(found.values, 4);
      expect(found.bits, closeTo(1.014098, 1e-6));
      // A fifth value passes a quarter of 16.
      expect(
          tokenBits(ints([for (var i = 0; i < 16; i++) i % 5], 4), 4), isNull);
      // As 8-byte values, the same words cycle through four pairs.
      final pairs =
          tokenBits(ints([for (var i = 0; i < 32; i++) i % 8], 4), 8)!;
      expect(pairs.values, 4);
      expect(pairs.bits, closeTo(1.014098, 1e-6));
    });
    test('thousands of values are judged on a longer sample', () {
      // 1000 codes in random order: 870 of the first 2048 are distinct.
      final random = Random(14);
      final codes = [
        for (var i = 0; i < 1000; i++) random.nextInt(0x100000000)
      ];
      final input = ints(
          [for (var i = 0; i < 20000; i++) codes[random.nextInt(1000)]], 4);
      expect(tokenBits(Uint8List.sublistView(input, 0, 8192), 4), isNull);
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      expect(chosen.join?.$1, TransformId.tokenizeNumeric);
      // Ten bits a code, and the codes.
      expect(chosen.size, lessThan(20000 * 10.5 / 8 + 4000));
      expect(openzl.decode(openzl.encode(input)), input);
      // Not in text, where Zstandard does better.
      Plan stored(Uint8List data, int nodes, bool column) => Plan(data);
      Plan? tokens(bool text) =>
          tokenPlan(input, input.length, 64, stored, text: text);
      expect(tokens(false), isNotNull);
      expect(tokens(true), isNull);
    });
    test('the decoder reads each width from any alignment', () {
      final random = Random(13);
      for (final width in [1, 2, 3, 4, 8]) {
        for (final indexWidth in [1, 2, 4]) {
          // 300 entries, so 2-byte indices pass 255; at an odd offset.
          final size = indexWidth == 1 ? 200 : 300;
          final bytes = Uint8List(1 + size * width);
          for (var i = 1; i < bytes.length; i++) {
            bytes[i] = random.nextInt(256);
          }
          final alphabet = Uint8List.sublistView(bytes, 1);
          const count = 500;
          final picks = [for (var i = 0; i < count; i++) random.nextInt(size)];
          final indices = Uint8List(count * indexWidth);
          for (var i = 0; i < count; i++) {
            indices[i * indexWidth] = picks[i] & 255;
            if (indexWidth > 1) {
              indices[i * indexWidth + 1] = picks[i] >>> 8;
            }
          }
          final expected = <int>[
            for (final p in picks)
              ...alphabet.sublist(p * width, (p + 1) * width),
          ];
          expect(untokenize(alphabet, width, indices, indexWidth), expected);
          // An index past the alphabet, last.
          indices[(count - 1) * indexWidth] = size & 255;
          if (indexWidth > 1) {
            indices[(count - 1) * indexWidth + 1] = size >>> 8;
          }
          expect(
            () => untokenize(alphabet, width, indices, indexWidth),
            throwsA(isA<FormatException>()
                .having((e) => e.message, 'message', 'Invalid token index')),
          );
        }
      }
    });
  });

  group('Fields', () {
    // [count] records of an id, seconds, a code, flags and a float.
    Uint8List logRecords(int count, Random random) {
      final view = ByteData(count * 16);
      var seconds = 1765880000;
      for (var i = 0; i < count; i++) {
        seconds += random.nextInt(3);
        view
          ..setUint32(16 * i, i + 1, Endian.little)
          ..setUint32(16 * i + 4, seconds, Endian.little)
          ..setUint16(16 * i + 8,
              const [1, 1, 1, 2, 2, 3, 7][random.nextInt(7)], Endian.little)
          ..setUint16(
              16 * i + 10, random.nextInt(10) == 0 ? 0x8001 : 1, Endian.little)
          ..setFloat32(
              16 * i + 12, 50 + random.nextDouble() * 10, Endian.little);
      }
      return view.buffer.asUint8List();
    }

    // [count] records of [widths.length] fields, each byte from [byte].
    Uint8List fieldRecords(
      int count,
      List<int> widths,
      int Function(int record, int field, int b) byte,
    ) {
      final out = <int>[];
      for (var i = 0; i < count; i++) {
        for (var f = 0; f < widths.length; f++) {
          for (var b = 0; b < widths[f]; b++) {
            out.add(byte(i, f, b) & 255);
          }
        }
      }
      return Uint8List.fromList(out);
    }

    test('fields are cut from records and joined back', () {
      final records = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      final fields = splitFields(records, [1, 3], 4);
      expect(fields, [
        [1, 5],
        [2, 3, 4, 6, 7, 8],
      ]);
      expect(joinFields(fields, [1, 3], 2, 4), records);
      // Words of 4 and 2 bytes, and bytes, from views at each alignment.
      final random = Random(19);
      for (final widths in const [
        [4, 4, 2, 2, 4],
        [2, 1, 1],
        [8, 4],
        [3, 1],
      ]) {
        final size = widths.reduce((a, b) => a + b);
        final bytes = [for (var i = 0; i < 50 * size; i++) random.nextInt(256)];
        for (var start = 0; start < 4; start++) {
          final src = Uint8List(start + bytes.length)..setAll(start, bytes);
          final view = Uint8List.sublistView(src, start);
          final fields = splitFields(view, widths, size);
          var offset = 0;
          for (var f = 0; f < widths.length; f++) {
            expect(fields[f], [
              for (var r = 0; r < 50; r++)
                ...bytes.sublist(
                    r * size + offset, r * size + offset + widths[f]),
            ]);
            offset += widths[f];
          }
          final moved = [
            for (final field in fields)
              Uint8List.sublistView(
                  Uint8List(start + field.length)..setAll(start, field), start),
          ];
          expect(joinFields(moved, widths, 50, size), bytes);
        }
      }
    });
    test('records split into a stream per field', () {
      final input = logRecords(8192, Random(14));
      const widths = [4, 4, 2, 2, 4];
      const codec = OpenZLCodec(graph: OpenZLGraph.fields, fields: widths);
      final frame = codec.encode(input);
      expect(openzl.decode(frame), input);
      // Each field planned on its own beats a stream per byte position.
      expect(
        frame.length,
        lessThan(
            const OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 16)
                .encode(input)
                .length),
      );
      final chosen = choosePlan(input, OpenZLGraph.fields, 4, 3, widths);
      expect(chosen.join?.$1, TransformId.splitByStruct);
      // Each field becomes records of its width.
      expect([for (final field in chosen.inputs) field.nodes.last.$1],
          List.filled(5, TransformId.fromStruct));
      expect([
        for (final field in chosen.inputs) field.nodes.last.$2
      ], [
        [4],
        [4],
        [2],
        [2],
        [4],
      ]);
      // The ids count up by one: their first value and the stride.
      expect(chosen.inputs.first.size, lessThan(64));
      expect(chosen.transforms, lessThanOrEqualTo(64));
    });
    test('fields of any width, at any offset, over several blocks', () {
      final random = Random(15);
      const widths = [3, 1, 8, 5];
      // 70,000 records of 17 bytes: a counter, a code, a time and text.
      var time = 0;
      final records = fieldRecords(70000, widths, (i, f, b) {
        if (f == 2 && b == 0) {
          time += 1000 + random.nextInt(50);
        }
        return switch (f) {
          0 => i >>> (8 * b),
          1 => const [0, 0, 1, 9][random.nextInt(4)],
          2 => b < 4 ? time >>> (8 * b) : 0x17,
          _ => 'abcde'.codeUnitAt(random.nextInt(5)),
        };
      });
      final src = Uint8List(records.length + 3)..setAll(3, records);
      final input = Uint8List.sublistView(src, 3);
      for (final checksum in [true, false]) {
        final codec = OpenZLCodec(
          graph: OpenZLGraph.fields,
          fields: widths,
          checksum: checksum,
        );
        final frame = codec.encode(input);
        expect(codec.decode(frame), input);
        expect(
          frame.length,
          lessThan(OpenZLCodec(graph: OpenZLGraph.zstd, checksum: checksum)
              .encode(input)
              .length),
        );
      }
    });
    test('a block the split does not pay for is planned whole', () {
      // 32 random bytes take more split than stored.
      final random = Random(17);
      final noise = Uint8List.fromList(
          [for (var i = 0; i < 32; i++) random.nextInt(256)]);
      expect(
        choosePlan(noise, OpenZLGraph.fields, 4, 3, const [1, 1, 1, 1]).size,
        choosePlan(noise, OpenZLGraph.auto, 4).size,
      );
      // 31 constant fields of 100 bytes: their transforms would cost more
      // than a frame of 3100 bytes may spend.
      final widths = List.filled(31, 1);
      final input = fieldRecords(100, widths, (i, f, b) => f);
      final chosen = choosePlan(input, OpenZLGraph.fields, 4, 3, widths);
      expect(chosen.join?.$1, isNot(TransformId.splitByStruct));
      expect(chosen.size, choosePlan(input, OpenZLGraph.auto, 4).size);
      final codec = OpenZLCodec(graph: OpenZLGraph.fields, fields: widths);
      expect(codec.decode(codec.encode(input)), input);
    });
    test('a field of few values is tokenized', () {
      final random = Random(18);
      // 300 codes of 32 bits beside a counter.
      var code = 0;
      final input = fieldRecords(16384, const [4, 4], (i, f, b) {
        if (f == 0 && b == 0) {
          code = random.nextInt(300) * 1000003;
        }
        return (f == 0 ? code : i) >>> (8 * b);
      });
      final chosen = choosePlan(input, OpenZLGraph.fields, 4, 3, const [4, 4]);
      expect(chosen.inputs.first.join?.$1, TransformId.tokenizeNumeric);
      const codec = OpenZLCodec(graph: OpenZLGraph.fields, fields: [4, 4]);
      expect(codec.decode(codec.encode(input)), input);
    });

    // [count] records of [width] bytes: a counter of 4 bytes, then by turns
    // a byte of a few values and one that never changes.
    Uint8List counted(int count, int width, Random random) =>
        fieldRecords(count, [4, width - 4], (i, f, b) {
          return f == 0
              ? (i * 7) >>> (8 * b)
              : (b.isEven ? const [0, 0, 0, 1, 7][random.nextInt(5)] : b);
        });

    // [count] records of [size] walks of 4 bytes, far apart, in steps up or
    // down of [mean] and at most 100 more or less.
    Uint8List walkRecords(int count, int size, int mean, Random random) {
      final walks = [for (var f = 0; f < size; f++) (37 * f + 5) << 20];
      return fieldRecords(count, List.filled(size, 4), (i, f, b) {
        if (b == 0) {
          final step = mean + random.nextInt(201) - 100;
          walks[f] += random.nextBool() ? step : -step;
        }
        return walks[f] >>> (8 * b);
      });
    }

    test('the width of records is found', () {
      final random = Random(20);
      for (final width in [5, 6, 7, 9, 12, 13, 16, 24, 33, 50, 64]) {
        expect(recordWidth(counted(4000, width, random)), width);
      }
      // Pixels: three smooth channels.
      final pixels = fieldRecords(9000, const [1, 1, 1],
          (i, f, b) => i ~/ (20 + 9 * f) + 80 * f + random.nextInt(2));
      expect(recordWidth(pixels), 3);
      // Integers, which have plans of their own, and records too wide.
      expect(recordWidth(counted(4000, 8, random)), 0);
      expect(
          recordWidth(fieldRecords(4000, const [4], (i, f, b) => i >> 8 * b)),
          0);
      expect(recordWidth(counted(4000, 65, random)), 0);
      // Bytes that repeat at every distance or at none, and text.
      expect(recordWidth(Uint8List(5000)), 0);
      expect(
        recordWidth(Uint8List.fromList(
            [for (var i = 0; i < 20000; i++) random.nextInt(256)])),
        0,
      );
      final text = StringBuffer();
      while (text.length < 20000) {
        text.write(const [
          'record ',
          'of ',
          'fields, ',
          'a ',
          'stream\n'
        ][random.nextInt(5)]);
      }
      expect(recordWidth(utf8.encoder.convert('$text')), 0);
    });
    test('a sample takes whole records from the start to the end', () {
      final records = fieldRecords(100, const [3], (i, f, b) => i);
      expect(sampleRecords(records, 3, 300), same(records));
      expect(sampleRecords(records, 3, 26), [
        for (final i in [0, 1, 32, 33, 65, 66, 98, 99]) ...[i, i, i],
      ]);
    });
    test('the fields of records are found', () {
      final random = Random(21);
      // A code of 4 bytes, a time of 8 and a letter.
      var time = 1 << 30, code = 0;
      final records = fieldRecords(20000, const [4, 8, 1], (i, f, b) {
        if (b == 0) {
          time += random.nextInt(2000);
          code = random.nextInt(300) * 1000003;
        }
        return switch (f) {
          0 => code >>> (8 * b),
          1 => b < 4 ? time >>> (8 * b) : 0,
          _ => 65 + random.nextInt(4),
        };
      });
      // A width of 13 leaves no alignment: blocks cut these records at any
      // byte, so fields may start at any.
      final (:widths, :size) = recordFields(records, 13);
      expect(widths, [4, 8, 1]);
      // About 8.2, 11 to 17 and 2 bits a record.
      expect(size, inInclusiveRange(20000 * 21 / 8, 20000 * 30 / 8));
      // Constant bytes cost nothing but the graph of two fields.
      final constant = recordFields(Uint8List(12000), 12);
      expect(constant.widths, hasLength(2));
      expect(constant.size, closeTo(48, 1e-6));
    });
    test('pixels split into channels of differences', () {
      final random = Random(28);
      // Three channels that change by at most 3 from pixel to pixel.
      final last = [40, 120, 200];
      final pixels = fieldRecords(20000, const [1, 1, 1],
          (i, f, b) => last[f] = (last[f] + random.nextInt(7) - 3) & 255);
      expect(recordWidth(pixels), 3);
      expect(recordFields(pixels, 3).widths, [1, 1, 1]);
      final chosen = choosePlan(pixels, OpenZLGraph.auto, 4);
      expect(chosen.join?.$1, TransformId.splitByStruct);
      for (final channel in chosen.inputs) {
        expect([for (final (id, _) in channel.nodes) id],
            contains(TransformId.delta));
      }
      // 2.8 bits a step.
      expect(chosen.size, lessThan(60000 * 3.1 / 8));
      expect(openzl.decode(openzl.encode(pixels)), pixels);
    });
    test('a field of integers is planned as integers beside its bytes', () {
      // 40 codes whose four bytes count up: small differences, but fewer
      // bits as tokens. A field of 4 bytes tries both.
      final random = Random(29);
      var code = 0;
      final input = fieldRecords(20000, const [4, 4], (i, f, b) {
        if (f == 0 && b == 0) {
          code = random.nextInt(40) * 5;
        }
        return f == 0 ? code + b : i >>> (8 * b);
      });
      final chosen = choosePlan(input, OpenZLGraph.fields, 4, 3, const [4, 4]);
      expect(chosen.inputs.first.join?.$1, TransformId.tokenizeNumeric);
      expect(openzl.decode(openzl.encode(input)), input);
    });
    test('records of more fields than a block has transforms stay whole', () {
      final random = Random(30);
      final last = [for (var f = 0; f < 64; f++) 97 * f & 255];
      final input = fieldRecords(4000, List.filled(64, 1),
          (i, f, b) => last[f] = (last[f] + random.nextInt(3) - 1) & 255);
      expect(recordWidth(input), 64);
      expect(recordFields(input, 64).widths, List.filled(64, 1));
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      expect(chosen.join?.$1, isNot(TransformId.splitByStruct));
      expect(chosen.transforms, lessThanOrEqualTo(64));
      expect(openzl.decode(openzl.encode(input)), input);
    });
    test('auto splits records into fields', () {
      final input = logRecords(65536, Random(22));
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      expect(chosen.join?.$1, TransformId.splitByStruct);
      expect(chosen.transforms, lessThanOrEqualTo(64));
      // As small as with the fields named, within a hundredth.
      final named =
          choosePlan(input, OpenZLGraph.fields, 4, 3, const [4, 4, 2, 2, 4]);
      expect(chosen.size * 100, lessThan(named.size * 101));
      expect(openzl.decode(openzl.encode(input)), input);
    });
    test('auto stores the bytes after the last whole record', () {
      final random = Random(23);
      final records = counted(30000, 13, random);
      final src = Uint8List(records.length + 3)..setAll(3, records);
      final input = Uint8List.sublistView(src, 3, src.length - 5);
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      expect(chosen.join?.$1, TransformId.splitN);
      final [split, rest] = chosen.inputs;
      expect(split.join?.$1, TransformId.splitByStruct);
      expect(rest.data, input.sublist(input.length - 8));
      for (final checksum in [true, false]) {
        final codec = OpenZLCodec(checksum: checksum);
        expect(codec.decode(codec.encode(input)), input);
      }
    });
    test('auto finds records cut anywhere by blocks', () {
      // 1 MiB is not a multiple of 13 bytes: the second and third blocks
      // start inside a record.
      final input = counted(180000, 13, Random(24));
      final frame = openzl.encode(input);
      expect(openzl.decode(frame), input);
      expect(
        frame.length * 100,
        lessThan(const OpenZLCodec(
                graph: OpenZLGraph.fields,
                fields: [4, 1, 1, 1, 1, 1, 1, 1, 1, 1]).encode(input).length *
            110),
      );
    });
    test('records that repeat whole are told by three quarters', () {
      final random = Random(31);
      // 100 records of 11 bytes, the last three past their words, [distinct]
      // of them in turn, which differ in the bytes at [at] and after it.
      Uint8List rows(int distinct, int at) =>
          fieldRecords(100, const [11], (i, f, b) {
            final row = i % distinct;
            return b == at ? row : (b == at + 1 ? 7 * row : 200 + b);
          });
      for (final at in [1, 7, 9]) {
        expect(recordsRepeat(rows(25, at), 11), isTrue);
        expect(recordsRepeat(rows(26, at), 11), isFalse);
      }
      // 1000 rows in random order. A sample of 1024 repeats few of them, but
      // on the whole block each field would code again which row it is.
      final table = logRecords(1000, random);
      final input = Uint8List(16 * 20000);
      for (var p = 0; p < input.length; p += 16) {
        input.setRange(p, p + 16, table, 16 * random.nextInt(1000));
      }
      expect(recordWidth(input), 16);
      expect(recordsRepeat(input, 16), isTrue);
      final chosen = choosePlan(input, OpenZLGraph.auto, 4);
      final split =
          choosePlan(input, OpenZLGraph.fields, 4, 3, const [4, 4, 2, 2, 4]);
      expect(chosen.size * 3, lessThan(split.size * 2));
      expect(openzl.decode(openzl.encode(input)), input);
    });
    test('transpose weighs Zstandard on the whole block and columns', () {
      // Bytes grouped by position start with the noise of the lowest ones.
      // LZ4 tells that the rest repeats more, for records of 32 bytes, which
      // columns could hold, and of 64, which they could not.
      for (final size in [8, 16]) {
        final input = walkRecords(8000, size, 1000, Random(34));
        final chosen = choosePlan(input, OpenZLGraph.transpose, 4 * size);
        expect(chosen.join, isNull);
        expect(chosen.nodes.first.$1, TransformId.zstd);
        final codec =
            OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 4 * size);
        expect(codec.decode(codec.encode(input)), input);
      }
    });
    test('auto plans records whole when their split does not pay', () {
      final random = Random(25);
      void whole(Uint8List input) {
        final chosen = choosePlan(input, OpenZLGraph.auto, 4);
        expect(chosen.join?.$1, isNot(TransformId.splitByStruct));
        expect(chosen.join?.$1, isNot(TransformId.splitN));
        expect(openzl.decode(openzl.encode(input)), input);
      }

      // Below 4 KiB.
      whole(counted(300, 13, random));
      // Lines of one width that repeat as whole strings, which fields cut.
      const letters = 'abcdefghijklmnopqrstuvwxyz012345';
      final lines = [
        for (var i = 0; i < 60; i++)
          '{"name":"${[
            for (var j = 0; j < 24; j++) letters[random.nextInt(32)]
          ].join()}"}\n',
      ];
      for (final count in [400, 3000]) {
        final text = Uint8List.fromList([
          for (var i = 0; i < count; i++)
            ...lines[random.nextInt(60)].codeUnits,
        ]);
        expect(recordWidth(text), 36);
        whole(text);
      }
      // One line repeated: LZ4 already shrinks it more than 16 times.
      final line = 'sensor=12,ts=2026-12-14T15:27:30Z,value=123.45\n'.codeUnits;
      final repeated = Uint8List.fromList(
          [for (var i = 0; i < 100000; i++) line[i % line.length]]);
      expect(recordWidth(repeated), line.length);
      whole(repeated);
      expect(choosePlan(repeated, OpenZLGraph.auto, 4).nodes.single.$1,
          TransformId.lz4);
      // 12 walks: the split is smaller, but its transforms would cost more
      // than a frame of 7.5 KiB may spend.
      final walks = walkRecords(160, 12, 1000, random);
      final fields = List.filled(12, 4);
      expect(recordFields(walks, recordWidth(walks)).widths, fields);
      whole(walks);
      // Four times as many records may spend enough, and are split.
      final more = walkRecords(640, 12, 1000, random);
      expect(recordFields(more, recordWidth(more)).widths, fields);
      expect(choosePlan(more, OpenZLGraph.auto, 4).join?.$1,
          TransformId.splitByStruct);
    });
    group('transforms of a split block:', () {
      Plan fields(Uint8List input, List<int> widths) =>
          choosePlan(input, OpenZLGraph.fields, 4, 3, widths);
      Plan auto(Uint8List input) => choosePlan(input, OpenZLGraph.auto, 4);
      void restored(Uint8List input, List<int> widths) {
        final codec = OpenZLCodec(graph: OpenZLGraph.fields, fields: widths);
        expect(openzl.decode(codec.encode(input)), input);
        expect(openzl.decode(openzl.encode(input)), input);
      }

      test('each field takes those it wants in a large block', () {
        // 16 walks of four transforms each, with the split and a
        // conversion for each: more than the 64 of other blocks.
        final widths = List.filled(16, 4);
        final input = walkRecords(2000, 16, 0, Random(26));
        final split = fields(input, widths);
        expect(split.join?.$1, TransformId.splitByStruct);
        expect(split.transforms, 1 + 16 * (4 + 1));
        expect(split.work(input.length),
            lessThan(WorkBudget.blockLimit(input.length)));
        // A step takes 7.7 bits, where bytes grouped by position take 9.
        expect(split.size, lessThan(2000 * 16 * 8.2 / 8));
        expect(auto(input).size, split.size);
        restored(input, widths);
      });
      test('the most fields, over two blocks', () {
        final random = Random(31);
        final widths = List.filled(maxFields, 2);
        final last = [for (var f = 0; f < maxFields; f++) 997 * f];
        final input = fieldRecords(9000, widths, (i, f, b) {
          if (b == 0) {
            last[f] += random.nextInt(9) - 4;
          }
          return last[f] >>> (8 * b);
        });
        final block = Uint8List.sublistView(input, 0, 126 * 8000);
        expect(fields(block, widths).transforms, greaterThan(250));
        restored(input, widths);
      });
      test('a small block trims them to what it may spend', () {
        final widths = List.filled(20, 4);
        final input = walkRecords(500, 20, 0, Random(16));
        final limit = WorkBudget.blockLimit(input.length);
        final split = fields(input, widths);
        expect(split.join?.$1, TransformId.splitByStruct);
        // 101 would cost more than the limit; 64 would leave some unused.
        expect(split.transforms, inExclusiveRange(64, 1 + 20 * (4 + 1)));
        expect(split.work(input.length), lessThanOrEqualTo(limit));
        expect(split.work(input.length), greaterThan(limit * 9 ~/ 10));
        expect(split.size, lessThan(auto(input).size));
        restored(input, widths);
      });
      test('a block smaller whole than with trimmed fields stays whole', () {
        // 74 transforms of the 101 the fields want.
        final widths = List.filled(20, 4);
        final input = walkRecords(300, 20, 0, Random(16));
        expect(
            fields(input, widths).join?.$1, isNot(TransformId.splitByStruct));
        expect(fields(input, widths).size, auto(input).size);
        restored(input, widths);
      });
      test('constant fields take one each, as many as the block may spend', () {
        final widths = List.filled(40, 1);
        for (final (count, transforms) in [
          (400, inExclusiveRange(64, 81)),
          (600, equals(1 + 40 * (1 + 1))),
        ]) {
          final input = fieldRecords(count, widths, (i, f, b) => f);
          final split = fields(input, widths);
          expect(split.join?.$1, TransformId.splitByStruct);
          expect(split.transforms, transforms);
          restored(input, widths);
        }
      });
      test('auto keeps a block whole if its split saves too little', () {
        final widths = List.filled(16, 4);
        final input = walkRecords(400, 16, 0, Random(26));
        expect(recordFields(input, recordWidth(input)).widths, widths);
        final split = fields(input, widths), chosen = auto(input);
        expect(split.join?.$1, TransformId.splitByStruct);
        expect(chosen.join?.$1, isNot(TransformId.splitByStruct));
        // Smaller, but by less than a sixteenth.
        expect(split.size, lessThan(chosen.size));
        expect(split.size, greaterThan(chosen.size - chosen.size ~/ 16));
        restored(input, widths);
      });
    });
  });
  group('Huffman encoder', () {
    // Huffman codes [src] with the lengths [huffmanLengths] gives, checks
    // that they decode, and returns the lengths.
    Uint8List roundTrip(Uint8List src) {
      final counts = List<int>.filled(256, 0);
      for (final b in src) {
        counts[b]++;
      }
      final lengths = huffmanLengths(counts, 11);
      var bits = 0, kraft = 0;
      for (var s = 0; s < 256; s++) {
        expect(lengths[s] == 0, counts[s] == 0);
        if (lengths[s] != 0) {
          bits += counts[s] * lengths[s];
          kraft += 1 << (11 - lengths[s]);
        }
      }
      // The code is complete.
      expect(kraft, 1 << 11);
      final weights = huffmanWeights(lengths);
      final coded = encodeHuffman(src, weights, bits);
      expect(coded, hasLength((bits + 8) >>> 3));
      expect(
        decodeHuffman(HuffmanTable(weights), coded, src.length, false),
        src,
      );
      return lengths;
    }

    test('two values take one bit each', () {
      final lengths = roundTrip(Uint8List.fromList([5, 9, 9, 5, 9]));
      expect(lengths[5], 1);
      expect(lengths[9], 1);
    });
    test('equal counts of all bytes take eight bits each', () {
      final src = Uint8List.fromList([for (var i = 0; i < 512; i++) i]);
      expect(roundTrip(src), everyElement(8));
    });
    test('codes past the length limit are shortened', () {
      // Fibonacci counts make a tree 19 levels deep.
      final src = <int>[];
      var a = 1, b = 1;
      for (var s = 0; s < 20; s++) {
        src.addAll(List.filled(a, 3 * s));
        (a, b) = (b, a + b);
      }
      src.shuffle(Random(9));
      final lengths = roundTrip(Uint8List.fromList(src));
      expect(lengths.reduce(max), 11);
      // More frequent values never take longer codes.
      for (var s = 1; s < 20; s++) {
        expect(lengths[3 * s], lessThanOrEqualTo(lengths[3 * s - 3]));
      }
    });
  });
  group('FSE encoder', () {
    // FSE codes [src] in [states] states with the counts [fseNormalize]
    // gives, checks that the counts and the bytes decode, and returns the
    // counts.
    List<int> roundTrip(List<int> src, int states) {
      final bytes = Uint8List.fromList(src);
      final counts = List<int>.filled(256, 0);
      for (final b in bytes) {
        counts[b]++;
      }
      final last = bytes.reduce(max), log = fseTableLog(bytes.length, last);
      final norm = fseNormalize(counts, bytes.length, log);
      expect(norm, hasLength(last + 1));
      expect(norm.reduce((a, b) => a + b), 1 << log);
      for (var s = 0; s <= last; s++) {
        expect(norm[s] == 0, counts[s] == 0);
      }
      expect(readFseCounts(writeFseCounts(norm, log)), norm);
      final table = Uint8List(2 * norm.length);
      for (var s = 0; s < norm.length; s++) {
        table[2 * s] = norm[s];
        table[2 * s + 1] = norm[s] >>> 8;
      }
      final coded = encodeFse(bytes, norm, states);
      expect(decodeFse(table, coded, states, bytes.length), bytes);
      return norm;
    }

    test('the table log is the one Zstandard picks', () {
      // 11 bits for large blocks, fewer for small ones, but enough for the
      // largest byte.
      expect(fseTableLog(1 << 20, 255), 11);
      expect(fseTableLog(4096, 255), 9);
      expect(fseTableLog(100, 255), 7);
      expect(fseTableLog(10, 1), 5);
    });
    test('one byte more than states', () {
      // 32 slots, the spare one to the count rounded down the most.
      expect(roundTrip([0, 1, 1], 2), [11, 21]);
      expect(roundTrip([1, 0, 1, 1, 0], 4), [13, 19]);
    });
    test('two values in two or four states', () {
      final random = Random(3);
      final src = [
        for (var i = 0; i < 999; i++) random.nextInt(3) == 0 ? 7 : 3
      ];
      roundTrip(src, 2);
      roundTrip(src, 4);
    });
    test('a byte of probability 0.99 takes a fraction of a bit', () {
      final random = Random(4);
      final src = [
        for (var i = 0; i < 4096; i++)
          random.nextInt(100) == 0 ? 1 + random.nextInt(15) : 0,
      ];
      final norm = roundTrip(src, 4);
      final coded = encodeFse(Uint8List.fromList(src), norm, 4);
      // About 0.12 bits a byte.
      expect(coded.length, lessThan(4096 ~/ 8 ~/ 4));
    });
    test('rare bytes take a slot each', () {
      // 200 bytes once each, which would round to no slot, take one each
      // from the most frequent.
      final src = [for (var s = 0; s < 200; s++) s, ...List.filled(3896, 255)];
      src.shuffle(Random(5));
      final norm = roundTrip(src, 4);
      expect(norm.sublist(0, 200), everyElement(1));
      expect(norm[255], 512 - 200);
    });
    test('runs of absent bytes are written as repeats', () {
      // The first absent byte of a run is written as a zero count, the
      // others as repeats: none, 25 and 223 of them.
      final random = Random(6);
      const values = [0, 1, 3, 30, 255];
      final src = [
        for (var i = 0; i < 5000; i++) values[random.nextInt(5)],
      ];
      roundTrip(src, 2);
      roundTrip(src, 4);
    });
    test('states, sizes and counts are checked', () {
      final src = Uint8List.fromList([0, 1, 1, 0]);
      expect(() => encodeFse(src, [16, 16], 3), throwsArgumentError);
      expect(() => encodeFse(src, [16, 16], 4), throwsArgumentError);
      // A count of -1, which Zstandard writes for rare bytes.
      expect(() => encodeFse(src, [31, -1], 2), throwsArgumentError);
    });
    test('a byte without a count is coded within the tables', () {
      // Bounds are checked here when not compiled ahead of time.
      final src = Uint8List.fromList([0, 1, 2, 255, 1, 0, 255]);
      expect(encodeFse(src, [16, 16], 2), isNotEmpty);
      expect(encodeFse(src, [16, 0, 16], 4), isNotEmpty);
    });
  });
}
