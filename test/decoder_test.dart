// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';
import 'package:test/test.dart';

import 'fixtures/openzl_vectors.dart';
import 'utils.dart';

// Construct invalid blocks independently from the encoder, following
// meta/openzl src/openzl/common/wire_format.h.
List<int> _block(
  int id,
  List<int> h,
  List<int> data, {
  int size = 16,
  int version = 28,
}) =>
    [
      192 + version,
      165,
      177,
      215,
      0,
      1,
      size + 1,
      2,
      1,
      0,
      id,
      if (h.isEmpty) 0 else ...[1, h.length - 1],
      0,
      0,
      0,
      data.length,
      ...h,
      ...data,
      0,
    ];

// A frame of one block without checksums: [nodes] in decoder order, each
// with its header, over [payload], declaring [size] output bytes. Versions
// 16 to 20 have the legacy layout, and node IDs take 7 bits from 24.
Uint8List _frame(
  List<(int, List<int>)> nodes,
  List<int> payload,
  int size, {
  int version = 28,
}) {
  final modern = version >= 21, bits = version >= 24 ? 7 : 6;
  final n = nodes.length, bytes = (n + 7) ~/ 8;
  final ids = <int>[], flags = List.filled(bytes, 0), lengths = <int>[];
  var acc = 0, used = 0; // Node IDs, low bits first.
  for (final (i, (id, header)) in nodes.indexed) {
    acc |= id << used;
    for (used += bits; used >= 8; used -= 8) {
      ids.add(acc & 255);
      acc >>>= 8;
    }
    if (header.isNotEmpty) {
      flags[i ~/ 8] |= 1 << (i & 7);
      lengths.addAll(_varint(header.length - 1));
    }
  }
  if (used > 0) ids.add(acc);
  return Uint8List.fromList([
    192 + version,
    165,
    177,
    215,
    if (modern) ...[0, 1, ..._varint(size + 1)] else ...[0, ..._le32(size)],
    ..._varint(modern ? n + 1 : n),
    1,
    if (!modern) 0, // Block flags.
    ...List.filled(bytes, 0), // No custom IDs.
    ...ids,
    ...flags,
    ...lengths,
    ...List.filled(2 * bytes + (n * n.bitLength + 7) ~/ 8, 0),
    ..._varint(payload.length),
    for (final (_, header) in nodes) ...header,
    ...payload,
    if (modern) 0,
  ]);
}

List<int> _le32(int n) => [for (var i = 0; i < 32; i += 8) (n >>> i) & 255];

List<int> _varint(int n) {
  final out = <int>[];
  for (; n >= 128; n >>>= 7) {
    out.add(128 | (n & 127));
  }
  return out..add(n);
}

// A 64 KiB constant run through [deltas] 32-bit delta passes.
Uint8List _deltaChain(int deltas, {int version = 28}) => _frame(
      [
        (44, _varint(65536)),
        (10, [2]),
        for (var i = 0; i < deltas; i++) (1, [0, 0, 0, 0]),
        (9, []),
      ],
      [7],
      65536 + 4 * deltas,
      version: version,
    );

final class _Huge extends ListBase<int> {
  @override
  int get length => 0xffffffff;
  @override
  set length(int n) => throw UnsupportedError('immutable');
  @override
  int operator [](int i) => throw StateError('unexpected read');
  @override
  void operator []=(int i, int v) => throw UnsupportedError('immutable');
}

void main() {
  group('OpenZL rejection', () {
    final cases = <(List<int>, String)>[
      ([], 'Truncated OpenZL frame'),
      ([0, 0, 0, 0], 'Invalid OpenZL magic or version'),
      (fromHex('dca5b1d708'), 'Unsupported frame flags'),
      (fromHex('dca5b1d70002'), 'Expected a single serial input'),
      (fromHex('dca5b1d7000100'), 'Unknown output size'),
      (fromHex('dca5b1d700018080808010'), 'Oversized varint'),
      (fromHex('dca5b1d7040101914e'), 'Comment too long'),
      (fromHex('dca5b1d702010400'), 'Invalid header checksum'),
      (fromHex('dca5b1d70001040202'), 'Unsupported block layout'),
      (fromHex('dca5b1d7000104020101'), 'Unsupported OpenZL graph'),
      (fromHex('dca5b1d700010400'), 'Incorrect output size'),
      (fromHex('dca5b1d70001010101000000'), 'Trailing bytes'),
      (
        fromHex('dca5b1d70101040101036162630000000000'),
        'Invalid content checksum',
      ),
      (
        fromHex('dca5b1d70301046501010361626450392f8984669c3d00'),
        'Invalid block checksum',
      ),
      (_block(127, [], []), 'Unsupported OpenZL transform 127'),
      (_block(1, [], []), 'Invalid transform input'),
      (_block(23, [], []), 'Obsolete Zstandard transform'),
      (
        fromHex('c8a5b1d710000000010100002c01000000011042'),
        'Constant requires version 11',
      ),
      (_block(6, [1], [1]), 'Expected serial output'),
      (_block(6, [2], [1]), 'Invalid element width'),
      (_block(10, [4], []), 'Invalid numeric width'),
      (_block(22, [1], []), 'Unexpected transform header'),
      (_block(44, [0], [1]), 'Invalid transform parameter'),
      (_block(44, [1], []), 'Invalid constant'),
      (_block(44, [17], [0]), 'OpenZL output exceeds limit'),
      (_block(27, [], []), 'Invalid bitpack header'),
      (_block(27, [64], []), 'Invalid byte packing width'),
      (_block(27, [8], [0]), 'Invalid packed length'),
      (_block(27, [0, 9], [0]), 'Invalid packed length'),
      (_block(27, [0], [0, 0, 0]), 'OpenZL output exceeds limit'),
      (_block(62, [15], [0], version: 22), 'LZ4 requires version 23'),
      (_block(62, [15], []), 'Invalid LZ4 size'),
      (_block(62, [15], [0x50, 1]), 'Invalid LZ4 literals'),
      (_block(62, [15], [0x10, 1]), 'Invalid LZ4 tail'),
      (_block(62, [15], [0, 0, 0]), 'Invalid LZ4 match'),
      (_block(22, [], [0]), 'Invalid Zstandard width'),
      (_block(22, [], [1, 0, 0]), 'Unsupported Zstandard header'),
      (_block(22, [], [1, 32, 1, 9, 0, 0, 0, 1]), 'Trailing Zstandard data'),
      (_block(22, [], [1, 32, 1, 7, 0, 0]), 'Corrupt Zstandard payload'),
      (
        fromHex('c8a5b1d7780000000101000016000000050100000000'),
        'Invalid Zstandard magic',
      ),
      (
        fromHex('dca5b1d70001190501009c41200105010200000000028103000000aa0200'),
        'Unsupported numeric transform width or header',
      ),
    ];
    for (final (i, (data, message)) in cases.indexed) {
      test('$i $message', () {
        expect(
          () => openzl.decode(data),
          throwsWith<FormatException>('FormatException: $message'),
        );
      });
    }

    test('bounds before allocation', () {
      for (final width in [0, 3, 1048577]) {
        expect(
          () => OpenZLEncoder(
            graph: OpenZLGraph.transpose,
            recordWidth: width,
          ).convert([1, 2]),
          throwsWith<ArgumentError>(
            'Invalid argument(s): Expected whole records of 1 to 1048576 bytes',
          ),
        );
      }
      final frame = fromHex('dca5b1d70001ffffffff0f');
      expect(
        () => openzl.decode(frame),
        throwsWith<FormatException>(
          'FormatException: OpenZL output exceeds limit',
        ),
      );
      expect(
        () => const OpenZLDecoder(maxOutputSize: -1).convert([]),
        throwsWith<ArgumentError>('Invalid argument(s): Negative output limit'),
      );
      expect(
        () => openzl.encode(_Huge()),
        throwsWith<ArgumentError>(
          'Invalid argument(s): Input too large for a 32-bit size',
        ),
      );
      expect(
        () => const OpenZLEncoder(graph: OpenZLGraph.delta32).convert([1]),
        throwsWith<ArgumentError>(
          'Invalid argument(s): delta32 requires a multiple of four bytes',
        ),
      );
      for (final value in [-1, 256, 4294967296]) {
        expect(
          () => openzl.encode([value]),
          throwsWith<ArgumentError>(contains('Expected a byte: $value')),
        );
      }
    });
    test('transforms produce at most eight times the output', () {
      // The C decoder accepts all four frames: 65564 and 65568 bytes. Each
      // delta pass rewrites the whole stream, so the passes, not the
      // output, would set the decoding time.
      for (final version in [20, 28]) {
        expect(
          openzl.decode(_deltaChain(7, version: version)),
          hasLength(65564),
        );
        expect(
          () => openzl.decode(_deltaChain(8, version: version)),
          throwsWith<FormatException>(
            'FormatException: OpenZL transforms exceed work limit',
          ),
        );
      }
    });
    test('each transform costs 4 KiB of work, even for one byte', () {
      // Blocks of one Zstandard transform writing 'A'. The C decoder
      // accepts both frames; 16 transforms fit the 64 KiB allowance.
      Uint8List blocks(int n) => fromHex(
            'dca5b1d70001${(n + 1).toRadixString(16).padLeft(2, '0')}'
            '${'02010016000000000701200109000041' * n}00',
          );
      expect(openzl.decode(blocks(16)), fromHex('41' * 16));
      expect(
        () => openzl.decode(blocks(17)),
        throwsWith<FormatException>(
          'FormatException: OpenZL transforms exceed work limit',
        ),
      );
    });
    test('chunked conversions reject values that are not bytes', () {
      for (final converter in [openzl.encoder, openzl.decoder]) {
        for (final value in [-1, 256, 300]) {
          final sink = converter.startChunkedConversion(
            ChunkedConversionSink<List<int>>.withCallback((_) {}),
          );
          sink
            ..add([1, 2])
            ..addSlice([9, 3, 4, 9], 1, 3, false);
          expect(
            () => sink.addSlice([9, 5, value], 1, 3, false),
            throwsWith<ArgumentError>(
              'Invalid argument (input[5]): Expected a byte: $value',
            ),
          );
        }
      }
    });
    test('input limits in one-shot and chunked conversions', () {
      final frame = openzl.encode([1, 2, 3, 4]);
      const encoder = OpenZLEncoder(maxInputSize: 4);
      expect(encoder.convert([1, 2, 3, 4]), frame);
      expect(
        () => encoder.convert([1, 2, 3, 4, 5]),
        throwsWith<ArgumentError>('Invalid argument(s): Input exceeds limit'),
      );
      expect(OpenZLDecoder(maxInputSize: frame.length).convert(frame), [
        1,
        2,
        3,
        4,
      ]);
      expect(
        () => OpenZLDecoder(maxInputSize: frame.length - 1).convert(frame),
        throwsWith<FormatException>(
          'FormatException: OpenZL input exceeds limit',
        ),
      );

      // A chunked conversion fails on the chunk that passes the limit,
      // drops its input and closes without output.
      for (final (converter, input, message) in [
        (encoder, [1, 2, 3, 4, 5], 'Invalid argument(s): Input exceeds limit'),
        (
          OpenZLDecoder(maxInputSize: frame.length - 1),
          frame,
          'FormatException: OpenZL input exceeds limit',
        ),
      ]) {
        final output = <List<int>>[];
        var closed = false;
        final sink = converter.startChunkedConversion(
          ChunkedConversionSink<List<int>>.withCallback((chunks) {
            output.addAll(chunks);
            closed = true;
          }),
        );
        sink.add(input.sublist(0, 3));
        expect(() => sink.add(input.sublist(3)), throwsWith<Object>(message));
        sink
          ..add([0])
          ..close();
        expect(output, isEmpty);
        expect(closed, isTrue);
      }

      const codec = OpenZLCodec(maxInputSize: 9);
      expect(codec.encoder.maxInputSize, 9);
      expect(codec.decoder.maxInputSize, 9);
      expect(
        () => const OpenZLEncoder(maxInputSize: -1).convert([]),
        throwsWith<ArgumentError>('Invalid argument(s): Negative input limit'),
      );
      expect(
        () => const OpenZLDecoder(maxInputSize: -1).convert(frame),
        throwsWith<ArgumentError>('Invalid argument(s): Negative input limit'),
      );
    });
    test('every truncation and single-bit flip in checksummed C frames', () {
      for (final (_, _, flags, _, hex, _) in openzlVectors) {
        if (flags != 3) continue;
        final original = fromHex(hex);
        const decoder = OpenZLDecoder(maxOutputSize: 1024);
        for (var i = 0; i < original.length; i++) {
          expect(
            () => decoder.convert(Uint8List.sublistView(original, 0, i)),
            throwsWith<FormatException>(startsWith('FormatException: ')),
          );
          for (var bit = 1; bit <= 128; bit *= 2) {
            final bad = Uint8List.fromList(original);
            bad[i] ^= bit;
            expect(
              () => decoder.convert(bad),
              throwsWith<FormatException>(startsWith('FormatException: ')),
              reason: '$hex at $i bit $bit',
            );
          }
        }
      }
    });
  });
  test('a block is required even for empty content', () {
    // The C decoder rejects a bare end marker, but allows an empty block.
    expect(
      () => openzl.decode(fromHex('dca5b1d700010100')),
      throwsWith<FormatException>('FormatException: Missing OpenZL block'),
    );
    expect(openzl.decode(fromHex('dca5b1d70001020101000101016100')), [97]);
  });
  test('length-delimited comment before blocks', () {
    expect(openzl.decode(fromHex('dca5b1d70401040341424301010361626300')), [
      97,
      98,
      99,
    ]);
  });
}
