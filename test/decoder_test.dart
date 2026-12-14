// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:collection';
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
}) => [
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
