// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';
import 'package:openzl/src/algorithms/fse.dart';
import 'package:openzl/src/algorithms/huffman.dart';
import 'package:openzl/src/core/checksum.dart';
import 'package:openzl/src/core/format.dart';
import 'package:openzl/src/encoding/backend.dart';
import 'package:openzl/src/encoding/plan.dart';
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
    test('integers reshaped for Zstandard or split', () {
      final random = Random(5);
      var x = 20.0, y = 100.0;
      const deltas = [TransformId.zigzag, ...packed];
      // Few distinct codes: each byte position in a stream of its own.
      final codes =
          words(2000, 4, (_) => const [0, 0, 1, 3, 404][random.nextInt(5)]);
      expect(plan(codes), [TransformId.transposeSplit4, TransformId.toStruct]);
      // A float32 walk in steps of 0.01.
      final floats = words(5000, 4, float: true, (_) {
        x += (random.nextDouble() - 0.5) * 0.1;
        return (x * 100).round() / 100;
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
    test('a split that wins the sample is checked on the whole block', () {
      // Past the first 16 KiB, the codes still split.
      final random = Random(12);
      final codes =
          words(5000, 4, (_) => const [0, 0, 1, 3, 404][random.nextInt(5)]);
      expect(plan(codes), [TransformId.transposeSplit4, TransformId.toStruct]);
      // A float32 walk splits better on its first 16 KiB, but Zstandard
      // does better on all 64 KB.
      final walk = Random(5);
      var x = 20.0;
      final floats = words(16000, 4, float: true, (_) {
        x += (walk.nextDouble() - 0.5) * 0.1;
        return (x * 100).round() / 100;
      });
      final chosen = choosePlan(floats, OpenZLGraph.auto, 4);
      expect(chosen.join, isNull);
      expect(chosen.nodes.first.$1, TransformId.zstd);
      final codec = OpenZLCodec();
      expect(codec.decode(codec.encode(floats)), floats);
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
