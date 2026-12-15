// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';
import 'package:openzl/src/core/checksum.dart';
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
}
