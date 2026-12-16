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
// before 21 have the legacy layout, without the bitmap of nodes with several
// outputs before 16 and the number of inputs before 14. Node IDs take 7
// bits from 24.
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
    if (modern) ...[
      0,
      1,
      ..._varint(size + 1)
    ] else ...[
      if (version >= 14) 0,
      ..._le32(size)
    ],
    ..._varint(modern ? n + 1 : n),
    1,
    if (!modern) 0, // Block flags.
    ...List.filled(bytes, 0), // No custom IDs.
    ...ids,
    ...flags,
    ...lengths,
    ...List.filled(
      (version >= 16 ? 2 : 1) * bytes + (n * n.bitLength + 7) ~/ 8,
      0,
    ),
    ..._varint(payload.length),
    for (final (_, header) in nodes) ...header,
    ...payload,
    if (modern) 0,
  ]);
}

// The C library's Field LZ frame of 48 bytes from records of 2 bytes,
// without checksums, with parts replaced: the seven transforms' header
// sizes and [headers], the [distances] to their outputs, and the stored
// streams. Three conversions read 32-bit integers, two read records.
Uint8List _fieldLz({
  String headerSizes = '000000000000',
  String headers = '020202020218',
  String distances = '44440400',
  String matchExtras = '03000000',
  String offsets = '04000000',
  String tokens = 'd303',
  String literals = '0102030405060708',
}) {
  final streams = [matchExtras, '', offsets, tokens, literals];
  return fromHex(
    'dca5b1d70001310805000a85c260c014003f${headerSizes}0000$distances'
    '${streams.map((s) => _varint(s.length ~/ 2)).expand((b) => b).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}'
    '$headers${streams.join()}00',
  );
}

// A frame of [size] bytes in one block, without checksums: [nodes] in
// decoder order, as ID, header, output distance and number of variable
// inputs, over the [stored] streams. The nodes in [second] declare
// [outputs] outputs, the second at the distance it maps them to, and
// [padding] sets bits past the last node in their bitmap.
Uint8List _graph(
  List<(int, List<int>, int, int)> nodes,
  List<List<int>> stored,
  int size, {
  Map<int, int> second = const {},
  int outputs = 2,
  int padding = 0,
  int version = 28,
}) {
  final n = nodes.length, bytes = (n + 7) ~/ 8;
  final width = (stored.length + n + second.length - 1).bitLength;
  return Uint8List.fromList([
    ...[192 + version, 165, 177, 215, 0, 1, ..._varint(size + 1)],
    ...[..._varint(n + 1), ..._varint(stored.length)],
    ...List.filled(bytes, 0), // No custom IDs.
    ..._pack([for (final (id, _, _, _) in nodes) id], version < 24 ? 6 : 7),
    ..._pack([for (final (_, h, _, _) in nodes) h.isEmpty ? 0 : 1], 1),
    for (final (_, h, _, _) in nodes)
      if (h.isNotEmpty) ..._varint(h.length - 1),
    ..._pack([for (final (_, _, _, vo) in nodes) vo == 0 ? 0 : 1], 1),
    for (final (_, _, _, vo) in nodes)
      if (vo != 0) ..._varint(vo - 1),
    ..._pack([
      for (var i = 0; i < n; i++) second.containsKey(i) ? 1 : 0,
    ], 1)
      ..last |= padding,
    for (var i = 0; i < n; i++)
      if (second.containsKey(i)) ..._varint(outputs - 2),
    ..._pack([
      for (final (i, (_, _, d, _)) in nodes.indexed) ...[
        d,
        if (second[i] case final s?) s,
      ],
    ], width),
    for (final s in stored) ..._varint(s.length),
    for (final (_, h, _, _) in nodes) ...h,
    for (final s in stored) ...s,
    0,
  ]);
}

// [values] of [bits] bits each, low bits first.
List<int> _pack(List<int> values, int bits) {
  final out = <int>[];
  var acc = 0, used = 0;
  for (final v in values) {
    acc |= v << used;
    for (used += bits; used >= 8; used -= 8) {
      out.add(acc & 255);
      acc >>>= 8;
    }
  }
  return used > 0 ? (out..add(acc)) : out;
}

// Quantized integers: [codes] as integers of [width] bytes, and [bits].
Uint8List _quantize(
  List<int> codes,
  List<int> bits, {
  int id = 25,
  int width = 1,
  List<int> header = const [],
  int size = 4,
}) =>
    _graph(
      [
        (10, [width.bitLength - 1], 1, 0),
        (id, header, 0, 0),
        (9, [], 0, 0)
      ],
      [codes, bits],
      size,
    );

// FSE of [size] bytes: Zstandard normalized [counts], read by transform 52,
// and [bits], with the [header] of states and size.
Uint8List _fse(List<int> counts, List<int> bits, List<int> header, int size) =>
    _graph(
      [
        (52, [], 1, 0),
        (49, header, 0, 0),
      ],
      [counts, bits],
      size,
    );

// FSE with counts given as 16-bit integers instead.
Uint8List _fseTable(List<int> counts, List<int> bits, int size) => _graph(
      [
        (10, [1], 1, 0),
        (49, [2, size], 0, 0),
      ],
      [
        [
          for (final c in counts) ...[c & 255, (c >> 8) & 255]
        ],
        bits,
      ],
      size,
    );

// Huffman of [size] bytes, or with [wide] 16-bit symbols: byte [weights]
// and [bits], with the [header] of flags and size.
Uint8List _huffman(
  List<int> weights,
  List<int> bits,
  int size, {
  List<int>? header,
  bool wide = false,
}) =>
    _graph(
      [
        (10, [0], 1, 0),
        (wide ? 51 : 50, header ?? [0, wide ? size ~/ 2 : size], 0, 0),
        if (wide) (5, [], 0, 0),
      ],
      [weights, bits],
      size,
    );

// Tokenized integers, or with [id] 36 records: the [alphabet] and the
// [indices], each through a conversion node of ID and header.
Uint8List _tokens(
  List<int> alphabet,
  List<int> indices,
  int size, {
  int id = 37,
  (int, List<int>) alphabetNode = (10, const [1]),
  (int, List<int>) indexNode = (10, const [0]),
}) =>
    _graph(
      [
        (indexNode.$1, indexNode.$2, 1, 0),
        (alphabetNode.$1, alphabetNode.$2, 1, 0),
        (id, [], 0, 0),
        (id == 37 ? 9 : 5, [], 0, 0),
      ],
      [indices, alphabet],
      size,
    );

// Transform [id] with [header] on the integers of [width] bytes stored in
// [data], decoding to [size] bytes.
Uint8List _numeric(
  int id,
  List<int> header,
  int width,
  List<int> data,
  int size,
) =>
    _graph(
      [
        (10, [width.bitLength - 1], 0, 0),
        (id, header, 0, 0),
        (9, [], 0, 0),
      ],
      [data],
      size,
    );

// Sparse numbers: the [values], integers of [width] bytes, after runs of
// the repeated value in [header] as long as the [distances], integers of
// [distanceWidth] bytes.
Uint8List _sparse(
  List<int> distances,
  int distanceWidth,
  List<int> values,
  int width,
  List<int> header,
  int size,
) =>
    _graph(
      [
        (10, [width.bitLength - 1], 1, 0),
        (10, [distanceWidth.bitLength - 1], 1, 0),
        (66, header, 0, 0),
        (9, [], 0, 0),
      ],
      [values, distances],
      size,
    );

// PIVCO Huffman of [size] bytes: byte [weights], or of [width] bytes, and
// [bits], with the [header] of size and block size, in a frame of
// [version].
Uint8List _pivco(
  List<int> weights,
  List<int> bits,
  List<int> header,
  int size, {
  int width = 1,
  int version = 28,
}) =>
    _graph(
      [
        (10, [width.bitLength - 1], 1, 0),
        (67, header, 0, 0),
      ],
      [weights, bits],
      size,
    )..[0] = 192 + version;

// Weights of a code of symbol 0 in one bit and 1 and 2 in two.
const _three = [2, 1, 1];

// Partitioned integers of [size] bytes: the [buckets], bytes or integers
// of [bucketWidth] bytes, and the [offsets] in them, with [header].
Uint8List _partition(
  List<int> buckets,
  List<int> offsets,
  List<int> header,
  int size, {
  int bucketWidth = 1,
}) =>
    _graph(
      [
        (10, [bucketWidth.bitLength - 1], 1, 0),
        (64, header, 0, 0),
        (9, [], 0, 0),
      ],
      [buckets, offsets],
      size,
    );

// 16-bit integers from 10 in partitions of 4, 8 and 4 values.
const _ranges = [1, 10, 4, 8, 4];

// 2^64 - 1 as a varint.
const _max64 = [255, 255, 255, 255, 255, 255, 255, 255, 255, 1];

// LZ of [size] bytes in a frame of [version]: the [literals], and per
// sequence the [offsets], [literalLengths] and [matchLengths], integers
// of [width] bytes, with the [header] of the size.
Uint8List _lz(
  List<int> literals,
  List<int> offsets,
  List<int> literalLengths,
  List<int> matchLengths,
  int size, {
  int width = 1,
  List<int>? header,
  int version = 28,
}) =>
    _graph(
      [
        (10, [width.bitLength - 1], 2, 0),
        (10, [width.bitLength - 1], 2, 0),
        (10, [width.bitLength - 1], 2, 0),
        (19, header ?? _varint(size), 0, 0),
      ],
      [matchLengths, literalLengths, offsets, literals],
      size,
      version: version,
    );

// LZ of [size] bytes with muxed lengths: the [literals], and per sequence
// the [offsets], bytes, and a [muxed] byte, its long lengths in [long],
// integers of [width] bytes. [header] holds the split point and the bias.
Uint8List _mux(
  List<int> literals,
  List<int> offsets,
  List<int> muxed,
  List<int> long,
  int size, {
  List<int> header = const [4],
  int width = 1,
}) =>
    _graph(
      [
        (10, [width.bitLength - 1], 0, 0),
        (65, header, 2, 0),
        (10, [0], 2, 0),
        (19, _varint(size), 0, 0),
      ],
      [long, muxed, offsets, literals],
      size,
      second: {1: 1},
    );

// Sentinel of [size] bytes: the [values], integers of [width] bytes, the
// [exceptions], of [outWidth] bytes, and the [header] of the sentinel.
Uint8List _sentinel(
  List<int> values,
  int width,
  List<int> exceptions,
  int outWidth,
  List<int> header,
  int size, {
  int version = 28,
}) =>
    _graph(
      [
        (10, [outWidth.bitLength - 1], 1, 0),
        (10, [width.bitLength - 1], 1, 0),
        (18, header, 0, 0),
        (9, [], 0, 0),
      ],
      [exceptions, values],
      size,
      version: version,
    );

// Floats of [size] bytes, deconstructed: [signs], records of [width] bytes
// of sign and fraction, the [exponents], and the [header] of float type.
Uint8List _floats(
  List<int> signs,
  int width,
  List<int> exponents,
  List<int> header,
  int size,
) =>
    _graph(
      [
        (6, [width], 1, 0),
        (33, header, 0, 0),
        (9, [], 0, 0),
      ],
      [signs, exponents],
      size,
    );

// A bit split of [size] bytes: the [fields], stored, of integers of
// [widths] bytes, lowest field first, and the [header] of the output width
// and the bits of the fields. The decoder takes its inputs in reverse
// order.
Uint8List _bits(
  List<List<int>> fields,
  List<int> widths,
  List<int> header,
  int size, {
  int version = 28,
}) =>
    _graph(
      [
        for (final width in widths.reversed)
          (10, [width.bitLength - 1], fields.length - 1, 0),
        (63, header, 0, fields.length),
        (9, [], 0, 0),
      ],
      fields.reversed.toList(),
      size,
      version: version,
    );

// Merge sorted of [size] bytes: [bitsets], integers of [width] bytes, the
// [merged] 32-bit values, and the [header] of run sizes.
Uint8List _merge(
  List<int> bitsets,
  int width,
  List<int> merged,
  List<int> header,
  int size,
) =>
    _graph(
      [
        (10, [2], 1, 0),
        (10, [width.bitLength - 1], 1, 0),
        (43, header, 0, 0),
        (9, [], 0, 0),
      ],
      [
        [for (final v in merged) ..._le32(v)],
        bitsets,
      ],
      size,
    );

// Split by struct of [size] bytes: the [fields], stored, of records of
// [widths] bytes. The decoder takes its inputs in reverse order.
Uint8List _struct(
  List<List<int>> fields,
  List<int> widths,
  int size, {
  List<int> header = const [],
}) =>
    _graph(
      [
        for (final width in widths.reversed) (6, [width], fields.length - 1, 0),
        (41, header, 0, fields.length),
      ],
      fields.reversed.toList(),
      size,
    );

// [value], below 2^53, as a little-endian integer of 8 bytes.
List<int> _le64(int value) => [
      for (var i = 0; i < 8; i++, value ~/= 256) value % 256,
    ];

// 2^64 - [n], for [n] from 1 to 256, as [_le64] writes it.
List<int> _below64(int n) => [256 - n, ...List.filled(7, 255)];

// The nodes of [_mux], with its header and size 1, to build the outputs by
// hand, and streams of no long lengths, one sequence and "a".
const _muxNodes = [
  (10, [0], 0, 0),
  (65, [4], 2, 0),
  (10, [0], 2, 0),
  (19, [1], 0, 0),
];
const _muxStored = [
  <int>[],
  [0],
  [1],
  [97],
];

// Transform [id] of two stored streams, the second its first input.
Uint8List _join(int id, List<int> second, List<int> first, int size) =>
    _graph([(id, [], 0, 0)], [second, first], size);

// A frame of [size] bytes in the entropy format of versions before 15:
// [stream], decoded by transform [id] with [header]. The elements of
// transform 17 are then turned into bytes.
Uint8List _old(
  int id,
  List<int> stream,
  int size, {
  List<int> header = const [],
  int version = 14,
}) =>
    _frame(
      [(id, header), if (id == 17) (5, [])],
      stream,
      size,
      version: version,
    );

// The header of transform 17 for 16-bit elements, not transposed.
const _wide = [0, 2];

List<int> _le32(int n) => [for (var i = 0; i < 32; i += 8) (n >>> i) & 255];

// A 64-bit integer of [lo] and [hi] 32 bits, little-endian.
List<int> _u64(int lo, int hi) => [..._le32(lo), ..._le32(hi)];

List<int> _varint(int n) {
  final out = <int>[];
  for (; n >= 128; n >>>= 7) {
    out.add(128 | (n & 127));
  }
  return out..add(n);
}

// Four stored bytes run through [count] conversions that only relabel
// them: to integers, records and bytes again if [count] is odd, then pairs
// to integers and back.
Uint8List _relabels(int count, {int version = 28}) => _frame(
      [
        if (count.isOdd) ...[
          (10, [0]),
          (7, []),
          (5, [])
        ],
        for (var i = count.isOdd ? 3 : 0; i < count; i += 2) ...[
          (10, [0]),
          (9, []),
        ],
      ],
      [1, 2, 3, 4],
      4,
      version: version,
    );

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
      // One transform of one input, and two stored streams.
      (fromHex('dca5b1d700010402020000000000'), 'Unsupported block layout'),
      // Block flags past the two checksums, before version 21.
      (_relabels(3, version: 19)..[11] = 4, 'Unsupported block layout'),
      (_fieldLz(distances: '44440401'), 'Invalid stream distance'),
      (_fieldLz(distances: '44440500'), 'Invalid stream distance'),
      (_fieldLz(headers: '010202020218'), 'Invalid transform input'),
      (
        _fieldLz(headers: '020202020318', literals: '010203040506070809'),
        'Invalid transform input',
      ),
      (
        _fieldLz(headerSizes: '000000000001', headers: '0202020202181800'),
        'Invalid transform parameter',
      ),
      (
        _fieldLz(headerSizes: '000000000002', headers: '0202020202c0b802'),
        'OpenZL output exceeds limit',
      ),
      (_fieldLz(headers: '020202020210'), 'Invalid Field LZ size'),
      (_fieldLz(offsets: '05000000'), 'Invalid Field LZ offset'),
      (_fieldLz(offsets: '00000000'), 'Invalid Field LZ offset'),
      (
        _fieldLz(tokens: 'd703', matchExtras: '02000000'),
        'Invalid Field LZ literals',
      ),
      (_fieldLz(tokens: 'ff03'), 'Invalid Field LZ sequences'),
      (_fieldLz(offsets: '0400000004000000'), 'Invalid Field LZ sequences'),
      (_quantize([32], []), 'Invalid quantized code'),
      (_quantize([44], [], id: 26), 'Invalid quantized code'),
      (_quantize([9], [0]), 'Truncated quantized bits'),
      (_quantize([0, 0], [], width: 2), 'Invalid transform input'),
      (_quantize([0, 0], []), 'OpenZL output exceeds limit'),
      (
        _graph(
          [(30, [], 0, 0)],
          [
            [1, 2],
            [3],
          ],
          3,
        ),
        'Invalid split streams',
      ),
      (
        _graph(
          [(30, [], 0, 0)],
          [List.filled(40000, 0), List.filled(40000, 0)],
          3,
        ),
        'OpenZL output exceeds limit',
      ),
      (
        _graph(
          [
            (10, [0], 1, 0),
            (4, [], 0, 2)
          ],
          [
            [1],
            [2],
          ],
          2,
        ),
        'Invalid transform input',
      ),
      (_graph([(30, [], 0, 2)], [], 2), 'Unsupported block layout'),
      (_graph([(4, [], 0, 0)], [], 1), 'Invalid transform input'),
      (_graph([(4, [], 0, 100001)], [], 1), 'Too many OpenZL streams'),
      (
        _graph([(4, [], 1, 60000), (4, [], 0, 60000)], [], 1),
        'Too many OpenZL streams',
      ),
      // FSE: counts 16 and 16 over 32 states, each symbol one bit.
      (_fse([0x0b], [1], [2, 2], 2), 'Invalid FSE counts'),
      (_fse([0x10, 0x3f, 0], [0, 4], [2, 2], 2), 'Invalid FSE counts'),
      (_fse([0x10, 0x3f], [0, 4], [3, 2], 2), 'Invalid entropy header'),
      (_fse([0x10, 0x3f], [0, 4], [2, 3], 3), 'Invalid FSE bitstream'),
      (_fse([0x10, 0x3f], [0, 0, 16], [2, 2], 2), 'Invalid FSE bitstream'),
      (_fse([0x10, 0x3f], [], [2, 2], 2), 'Invalid entropy bitstream'),
      (_fse([0x10, 0x3f], [4, 0], [2, 2], 2), 'Invalid entropy bitstream'),
      (_fseTable([32], [1], 2), 'Invalid FSE counts'),
      (_fseTable([-2, 34], [1], 2), 'Invalid FSE counts'),
      (_fseTable([16, 15], [1], 2), 'Invalid FSE counts'),
      (_fseTable([8, 8], [1], 2), 'Invalid FSE counts'),
      (
        fromHex(
          'cea5b1d7008000000002020000740c02010001142a028013f0ffff4d04fe2602'
          'ffffffff5396aaaaf0cf0fd878963cc251c979e3cdc369c38c63498189718593'
          'd77d09afb7bf220d338e250526c6154e5ef725f201',
        ),
        'Entropy coding requires version 15',
      ),
      // Huffman: weights 1 and 1 give two codes of one bit.
      (_huffman([1, 1], [0x0d], 2), 'Invalid Huffman bitstream'),
      (_huffman([1], [5], 2), 'Invalid Huffman weights'),
      (_huffman([13, 1], [5], 2), 'Invalid Huffman weights'),
      (_huffman([1, 0, 0], [5], 2), 'Invalid Huffman weights'),
      (_huffman([1, 1, 1], [5], 2), 'Invalid Huffman weights'),
      (_huffman([12, 12, 12, 12], [5], 2), 'Invalid Huffman weights'),
      (_huffman([1, 1], [5], 2, header: [0]), 'Invalid entropy header'),
      (
        _huffman([1, 1], [5], 2, header: List.filled(10, 0)),
        'Invalid entropy header',
      ),
      (_huffman([1, 1], [5], 1, header: [0, 1]), 'Invalid entropy header'),
      (
        _huffman([1, 1], [5], 2, header: [0, 255, 255, 255, 255]),
        'OpenZL output exceeds limit',
      ),
      (
        _huffman([1, 1], List.filled(9, 1), 8, header: [1, 8]),
        'Invalid Huffman streams',
      ),
      (
        _huffman([1, 1], List.filled(10, 1), 5, header: [1, 5]),
        'Invalid Huffman streams',
      ),
      (
        _huffman([1, 1], [255, 255, 0, 0, 0, 0, 1, 1, 1, 1], 8, header: [1, 8]),
        'Invalid Huffman streams',
      ),
      (
        _graph(
          [
            (10, [1], 1, 0),
            (50, [0, 2], 0, 0),
          ],
          [
            [1, 0, 1, 0],
            [5],
          ],
          2,
        ),
        'Invalid transform input',
      ),
      // 16-bit Huffman: each stream starts with its symbols and bytes.
      (_huffman([1, 1], [1, 2, 3], 4, wide: true), 'Invalid Huffman streams'),
      (
        _huffman([1, 1], [2, 0, 0, 0, 5, 0, 0, 0, 5], 4, wide: true),
        'Invalid Huffman streams',
      ),
      (
        _huffman([1, 1], [3, 0, 0, 0, 1, 0, 0, 0, 5], 4, wide: true),
        'Invalid Huffman streams',
      ),
      (
        _huffman([1, 1], [2, 0, 0, 0, 1, 0, 0, 0, 13], 4, wide: true),
        'Invalid Huffman bitstream',
      ),
      (
        _huffman([1, 1], [1, 0, 0, 0, 1, 0, 0, 0, 3], 4, wide: true),
        'Invalid Huffman streams',
      ),
      (
        _huffman([1, 1], [2, 0, 0, 0, 1, 0, 0, 0, 5, 0], 4, wide: true),
        'Invalid Huffman streams',
      ),
      // Flatpack: an alphabet, then indices of as few bits as it needs.
      (_join(29, [1, 0], [1, 2], 8), 'Invalid flatpack'),
      (_join(29, [8], [1, 2, 3, 4], 1), 'Invalid flatpack'),
      (_join(29, [7], [1, 2, 3], 1), 'Invalid flatpack'),
      (_join(29, [1], List.filled(257, 0), 1), 'Invalid flatpack'),
      (
        _join(29, List.filled(9000, 1), [0, 1], 1),
        'OpenZL output exceeds limit',
      ),
      // Tokenization: an alphabet, then indices into it.
      (_tokens([1, 0, 2, 0], [2], 2), 'Invalid token index'),
      (
        _tokens([1, 0, 2, 0], [0, 0, 0, 0, 1, 0, 0, 0], 2,
            indexNode: (10, [3])),
        'Invalid token index',
      ),
      (
        _tokens([1, 0, 2, 0], [0], 2, indexNode: (6, [1])),
        'Invalid transform input',
      ),
      (_tokens([1, 0, 2, 0], [0], 2, id: 36), 'Invalid transform input'),
      (
        _tokens([1, 0, 2, 0], List.filled(40000, 0), 2),
        'OpenZL output exceeds limit',
      ),
      // N-way splits: no segments and a width, or segments alike.
      (
        _graph([
          (48, [0], 0, 0)
        ], [], 0),
        'Invalid transform parameter'
      ),
      (
        _graph([
          (40, [1, 0], 0, 0)
        ], [], 0),
        'Invalid transform parameter'
      ),
      (
        _graph([
          (48, [3], 0, 0)
        ], [], 0),
        'Invalid element width'
      ),
      (
        _graph([
          (40, [2], 0, 0)
        ], [], 0),
        'Invalid element width'
      ),
      (
        _graph(
          [
            (10, [0], 1, 0),
            (40, [], 0, 2)
          ],
          [
            [1],
            [2],
          ],
          2,
        ),
        'Invalid transform input',
      ),
      (
        _graph(
          [(40, [], 0, 2)],
          [List.filled(40000, 0), List.filled(40000, 0)],
          3,
        ),
        'OpenZL output exceeds limit',
      ),
      (
        fromHex(
          'caa5b1d71400000002040000440100010300050505050414243444031323334302122232420111213141',
        ),
        'OpenZL transform 4 requires version 11',
      ),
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
      (_block(22, [1], []), 'Truncated OpenZL frame'),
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
        'Invalid delta header',
      ),
      // The entropy format of versions before 15. Huffman and FSE blocks
      // start with 16 bits: the type, then 5 bits of the decoded size and 4
      // of the coded size from bit 7. A byte starts the other blocks.
      (_old(16, [0x06], 1), 'Invalid entropy stream'),
      (_old(16, [0x0a, 97, 0], 1), 'Invalid entropy stream'),
      (_old(16, [0x2d], 5), 'Invalid entropy stream'),
      (_old(16, [0x0d, 0x02, 0], 1), 'Invalid entropy stream'),
      (
        _old(16, [...List.filled(65, 0x0d), 0x0a, 97], 1),
        'Invalid entropy stream',
      ),
      (_old(16, [0x44, 1, 0], 1), 'Invalid element width'),
      (
        _old(16, [0x82, ..._varint(12500), 0], 10),
        'OpenZL output exceeds limit',
      ),
      (_old(16, [0x20, 0x11, 97], 2), 'Unsupported Huffman format'),
      (_old(16, [0, 0], 1), 'Invalid Huffman streams'),
      (_old(16, [0x80, 0x20, 1, 2], 1), 'Invalid Huffman streams'),
      (_old(16, [0, 0x24, 0x80, 0x10], 8), 'Invalid Huffman streams'),
      (_old(16, [0, 0x24, 0x82, 0x11], 8), 'Invalid Huffman weights'),
      (_old(16, [0, 0x24, 0x80, 0xd0], 8), 'Invalid Huffman weights'),
      (_old(16, [0, 0x24, 0x80, 0x00], 8), 'Invalid Huffman weights'),
      (_old(16, [0, 0x24, 0x81, 0x31], 8), 'Invalid Huffman weights'),
      (_old(16, [0, 0x24, 0x80, 0x20], 8), 'Invalid Huffman weights'),
      (_old(16, [0, 0x24, 0x81, 0xcc], 8), 'Invalid Huffman weights'),
      (_old(16, [0, 0x24, 0x05, 1], 8), 'Invalid Huffman weights'),
      // 16-bit Huffman: constant, stored, or a table log, the largest
      // symbol and the weights, as a block of bytes.
      (_old(17, [0x80, 0x10, 3], 2, header: _wide), 'Invalid Huffman streams'),
      (
        _old(17, [0x80, 0x60, 1, 2, 0, 0, 0, 0], 2, header: _wide),
        'Invalid Huffman streams',
      ),
      (
        _old(17, [0x80, 0x50, 1, 1, 0, 0, 0], 2, header: _wide),
        'Invalid Huffman streams',
      ),
      (
        _old(17, [0x80, 0x40, 0, 0, 1, 0], 2, header: _wide),
        'Invalid Huffman weights',
      ),
      (
        _old(17, [0x80, 0x40, 0, 21, 1, 0], 2, header: _wide),
        'Invalid Huffman weights',
      ),
      (
        _old(17, [0x80, 0x60, 0, 1, 1, 0, 0x0a, 1], 2, header: _wide),
        'Invalid Huffman weights',
      ),
      (
        _old(17, [0x80, 0x60, 0, 2, 1, 0, 0x12, 1], 2, header: _wide),
        'Invalid Huffman weights',
      ),
      // FSE: counts 16 and 16 over 32 states, and two states of 5 bits.
      (_old(15, [0x0a, 0], 1, header: [3]), 'Invalid entropy header'),
      (_old(15, [0x0a, 0], 1, header: [2, 2]), 'Invalid entropy header'),
      (_old(15, [0x81, 0x41, 0x10, 0x3f, 0, 4], 3), 'Invalid FSE bitstream'),
      (
        _old(17, [0x01, 0x41, 0x10, 0x3f, 0, 4], 4, header: _wide),
        'Invalid element width',
      ),
      // Transform 17: whether the elements were transposed, and their width.
      (_old(17, [0x0a, 0], 1, header: [0]), 'Invalid entropy header'),
      (_old(17, [0x0a, 0], 1, header: [0, 0]), 'Invalid entropy header'),
      (_old(17, [0x0a, 0, 0], 2, header: [0, 2, 0]), 'Invalid entropy header'),
      (_old(17, [0x0a, 0, 0, 0], 3, header: [0, 3]), 'Invalid element width'),
      (
        _old(17, [0x0a, 0, 0, 0], 3, header: [0, 3], version: 10),
        'Invalid element width',
      ),
      (_old(17, [0x1b, 1, 2, 3], 3, header: [1, 2]), 'Invalid element width'),
      (
        _old(16, [0x0a, 97], 1, version: 15),
        'Unsupported OpenZL transform 16',
      ),
      // Divide-by: the divisor, a varint, must leave every product in range.
      (_numeric(53, [], 1, [1], 1), 'Invalid divisor'),
      (_numeric(53, [0], 1, [1], 1), 'Invalid divisor'),
      (_numeric(53, [0x80, 0x02], 1, [1], 1), 'Invalid divisor'),
      (_numeric(53, [2], 1, [128], 1), 'Invalid quotient'),
      (
        _numeric(53, [0x80, 0x80, 0x80, 0x80, 0x10], 8, _u64(0, 1), 8),
        'Invalid quotient',
      ),
      (
        _numeric(53, [0x82, 0x80, 0x80, 0x80, 0x10], 8, _u64(-1, 0), 8),
        'Invalid quotient',
      ),
      (
        _numeric(53, [...List.filled(10, 0xff), 1], 8, _u64(1, 0), 8),
        'Oversized varint',
      ),
      // Range packing: the original width, then the minimum in as many bytes.
      (_numeric(35, [], 1, [1], 1), 'Invalid range pack header'),
      (_numeric(35, [1], 2, [1, 0], 1), 'Invalid range pack header'),
      (_numeric(35, [3], 1, [1], 3), 'Invalid range pack header'),
      (_numeric(35, [16], 1, [1], 16), 'Invalid range pack header'),
      (_numeric(35, [8, 1], 1, [1], 8), 'Invalid range pack header'),
      // Sparse numbers: one distance per value, and perhaps one more.
      (_sparse([1, 1, 1], 1, [5], 1, [], 4), 'Invalid sparse numbers'),
      (_sparse([1], 1, [5], 1, [7, 7], 2), 'Invalid sparse numbers'),
      (_sparse(_u64(1, 0), 8, [5], 1, [], 2), 'Invalid sparse numbers'),
      (
        _sparse([255, 255, 255, 255], 4, [], 1, [], 1),
        'OpenZL output exceeds limit',
      ),
      // PIVCO Huffman: the size, then a block size of 1 to 2^28 if any,
      // weights of a complete code, and bits that match it exactly.
      (
        _pivco(_three, [0x36, 1, 6], [6], 6, version: 26),
        'PIVCO Huffman requires version 27',
      ),
      (_pivco(_three, [0x36, 1, 6], [], 6), 'Truncated OpenZL frame'),
      (_pivco(_three, [0x36, 1, 6], [6, 0], 6), 'Invalid PIVCO Huffman header'),
      (
        _pivco(_three, [0x36, 1, 6], [6, 0x81, 0x80, 0x80, 0x80, 1], 6),
        'Invalid PIVCO Huffman header',
      ),
      (
        _pivco(_three, [0x36, 1, 6], [6, 0x80, 0x80, 0x80, 0x80, 0x10], 6),
        'Invalid PIVCO Huffman header',
      ),
      (
        _pivco(_three, [0x36, 1, 6], [0x80, 0x80, 0x40], 6),
        'OpenZL output exceeds limit',
      ),
      (
        _pivco([...List.filled(256, 0), 1], [], [5], 5),
        'Invalid PIVCO Huffman',
      ),
      (_pivco([1], [], [0], 0), 'Invalid PIVCO Huffman'),
      (_pivco([], [], [5], 5), 'Invalid PIVCO Huffman'),
      (_pivco([], [1], [0], 0), 'Invalid PIVCO Huffman'),
      (_pivco([13], [], [5], 5), 'Invalid PIVCO Huffman'),
      (_pivco([1, 1, 1], [0], [5], 5), 'Invalid PIVCO Huffman'),
      (_pivco(List.filled(256, 12), [], [5], 5), 'Invalid PIVCO Huffman'),
      (_pivco([0, 0], [], [5], 5), 'Invalid PIVCO Huffman'),
      (_pivco(_three, [0xf6, 1, 6], [6], 6), 'Invalid PIVCO Huffman'),
      (_pivco(_three, [0xf6, 0, 6], [6], 6), 'Invalid PIVCO Huffman'),
      (_pivco(_three, [0x36, 1, 6, 0], [6], 6), 'Invalid PIVCO Huffman'),
      (_pivco(_three, [0x36, 1], [6], 6), 'Invalid PIVCO Huffman'),
      (_pivco(_three, [0x36], [6], 6), 'Invalid PIVCO Huffman'),
      (_pivco([1, 1, 1, 1], [0x63], [5], 5), 'Invalid PIVCO Huffman'),
      (
        _pivco([2, 0, 1, 0, 1, 0], [0x36, 1, 6], [6], 6, width: 2),
        'Invalid transform input',
      ),
      // Partitioning: a preset, or the first value and 1 to 256 sizes, none
      // zero, summing to at most 2^64; a byte naming each partition.
      (_partition([0], [], [], 1), 'Invalid partition header'),
      (_partition([0], [], [0x1c], 1), 'Invalid partition header'),
      (_partition([0], [], [1, 0x80], 2), 'Truncated OpenZL frame'),
      (_partition([0], [], [0x28], 1), 'Invalid partition header'),
      (_partition([0], [], [0x28, 0], 1), 'Invalid partition header'),
      (_partition([0], [], [0x28, 3], 1), 'Invalid partition header'),
      (
        _partition([0], [], [0x28, ...List.filled(96, 0), 8], 1),
        'Invalid partition header',
      ),
      (_partition([0], [], [0x28, 1], 1), 'Invalid partition header'),
      (
        _partition([0], [], [8, ...List.filled(257, 1)], 1),
        'Invalid partition header',
      ),
      (_partition([0], [], [8], 1), 'Invalid partition header'),
      (_partition([0], [], [8, 5], 1), 'Invalid partition header'),
      (_partition([0], [], [8, 1, 0], 1), 'Invalid partition header'),
      (
        _partition([0], [], [8, ..._max64, 1, 1], 1),
        'Invalid partition header',
      ),
      (_partition([0], [], [0, 2, ..._max64], 1), 'Invalid partition header'),
      (_partition([0, 1, 3, 1], [0x2e, 0], _ranges, 8), 'Invalid partition'),
      (
        _partition([0, 1, 2, 1], [0x2e], _ranges, 8),
        'Invalid partition offsets',
      ),
      (
        _partition([0, 0, 1, 0, 2, 0, 1, 0], [0x2e, 0], _ranges, 8,
            bucketWidth: 2),
        'Invalid transform input',
      ),
      (
        _partition(List.filled(9000, 0), [], [3, 1, 1], 8),
        'OpenZL output exceeds limit',
      ),
      // LZ: a varint size, sequences of equal counts, literals and matches
      // within the output; offset 0 is invalid, as the specification says.
      (_lz([97], [], [], [], 1, version: 23), 'LZ requires version 24'),
      (_lz([97], [], [], [], 1, header: []), 'Truncated OpenZL frame'),
      (_lz([97], [], [], [], 1, header: [1, 0]), 'Invalid LZ sequences'),
      (_lz([97, 98], [1], [1], [], 2), 'Invalid LZ sequences'),
      (_lz([97, 98], [1], [3], [0], 2), 'Invalid LZ literals'),
      (_lz([97, 98, 99], [1], [3], [0], 2), 'Invalid LZ literals'),
      (_lz([97, 98], [0], [1], [1], 3), 'Invalid LZ match'),
      (_lz([97, 98], [2], [1], [1], 3), 'Invalid LZ match'),
      (_lz([97, 98], [1], [1], [3], 3), 'Invalid LZ match'),
      (_lz([97, 98, 99], [], [], [], 2), 'Invalid LZ literals'),
      (_lz([97, 98, 99], [], [], [], 4), 'Invalid LZ literals'),
      (
        _lz([97, 98], [1, 0, 0, 0, 1, 0, 0, 0], _le64(1), _le64(0), 2,
            width: 8),
        'Invalid LZ sequences',
      ),
      (
        _graph([
          (10, [0], 2, 0),
          (19, [1], 0, 0)
        ], [
          [1],
          [1],
          [1],
          [97],
        ], 1),
        'Invalid transform input',
      ),
      (
        _lz([97], [], [], [], 1, header: _varint(100000)),
        'OpenZL output exceeds limit',
      ),
      // Sentinel: a varint that fits the values, which are no wider than
      // the exceptions, one exception per sentinel.
      (
        _sentinel([1], 1, [], 1, [], 1, version: 23),
        'Sentinel requires version 24',
      ),
      (_sentinel([1], 1, [], 1, [0x80], 1), 'Truncated OpenZL frame'),
      (_sentinel([1], 1, [], 1, [0x80, 2], 1), 'Invalid sentinel'),
      (
        _sentinel([1], 1, [], 1, [0x80, 0x80, 0x80, 0x80, 0x10], 1),
        'Invalid sentinel',
      ),
      (_sentinel([1, 0], 2, [], 1, [], 2), 'Invalid sentinel'),
      (
        _sentinel([255, 255], 1, [1], 1, [], 2),
        'Invalid sentinel exceptions',
      ),
      (_sentinel([1], 1, [2], 1, [], 1), 'Invalid sentinel exceptions'),
      (
        _graph([
          (10, [0], 1, 0),
          (18, [], 0, 0),
          (9, [], 0, 0)
        ], [
          [1],
          [2],
        ], 1),
        'Invalid transform input',
      ),
      (
        _sentinel(List.filled(9000, 1), 1, [], 8, [], 8),
        'OpenZL output exceeds limit',
      ),
      // Split by struct: one stream of records per field, as many records
      // in each.
      (
        _struct([
          [1, 2],
          [3, 4]
        ], [
          1,
          2
        ], 4),
        'Invalid split streams'
      ),
      (
        _graph([
          (10, [0], 1, 0),
          (6, [1], 1, 0),
          (41, [], 0, 2)
        ], [
          [1],
          [2],
        ], 2),
        'Invalid transform input',
      ),
      (
        _graph([
          (41, [], 0, 1)
        ], [
          [1],
        ], 1),
        'Invalid transform input',
      ),
      (_graph([(41, [], 0, 0)], [], 0), 'Invalid transform input'),
      (
        _struct([List.filled(40000, 0), List.filled(40000, 0)], [1, 1], 3),
        'OpenZL output exceeds limit',
      ),
      (
        fromHex(openzlVectors.firstWhere((v) => v.$1 == 35 && v.$2 == 9).$5)
          ..[0] = 0xc8,
        'OpenZL transform 41 requires version 9',
      ),
      // Float deconstruction: a float type, and one record of sign and
      // fraction, as wide as the type needs, per exponent.
      (_floats([1, 0, 0], 3, [127], [], 4), 'Invalid float type'),
      (_floats([1, 0, 0], 3, [127], [3], 4), 'Invalid float type'),
      (_floats([1, 0, 0], 3, [127], [0, 0], 4), 'Invalid float type'),
      (_floats([1, 0], 2, [127], [0], 4), 'Invalid transform input'),
      (
        _floats([1, 0, 0, 1, 0, 0], 3, [127], [0], 4),
        'Invalid transform input',
      ),
      (
        _graph([
          (10, [0], 1, 0),
          (33, [1], 0, 0),
          (9, [], 0, 0),
        ], [
          [1],
          [2],
        ], 2),
        'Invalid transform input',
      ),
      (
        _floats(List.filled(60000, 0), 3, List.filled(20000, 0), [0], 4),
        'OpenZL output exceeds limit',
      ),
      // Bit split: a header of output width and nonzero field bits that
      // fit in it, the last left out only when the fields fill it, and
      // fields of the fewest bytes that hold their bits.
      (
        _bits([
          [1],
          [2]
        ], [
          1,
          1
        ], [], 1),
        'Invalid bit split header'
      ),
      (
        _bits([
          [1],
          [2]
        ], [
          1,
          1
        ], [
          3
        ], 1),
        'Invalid bit split header'
      ),
      (
        _bits([
          [1],
          [2]
        ], [
          1,
          1
        ], [
          2,
          0
        ], 2),
        'Invalid bit split header'
      ),
      (
        _bits([
          [1],
          [2]
        ], [
          1,
          1
        ], [
          1,
          5,
          4
        ], 1),
        'Invalid bit split header'
      ),
      (
        _bits([
          [1]
        ], [
          1
        ], [
          2,
          4,
          4,
          4
        ], 2),
        'Invalid bit split header'
      ),
      (
        _bits([
          [1],
          [2]
        ], [
          1,
          1
        ], [
          1,
          8
        ], 1),
        'Invalid bit split header'
      ),
      (
        _bits([
          [1, 0],
          [2]
        ], [
          2,
          1
        ], [
          2,
          4
        ], 2),
        'Invalid transform input',
      ),
      (
        _bits([
          [1, 2],
          [2]
        ], [
          1,
          1
        ], [
          2,
          4
        ], 2),
        'Invalid transform input'
      ),
      (
        _graph([
          (10, [0], 1, 0),
          (63, [2, 4], 0, 2),
          (9, [], 0, 0),
        ], [
          [1],
          [2],
        ], 2),
        'Invalid transform input',
      ),
      (
        _graph([
          (63, [1], 0, 1)
        ], [
          [1],
        ], 1),
        'Invalid transform input',
      ),
      (
        _graph([
          (63, [1], 0, 0),
          (9, [], 0, 0),
        ], [], 0),
        'Invalid transform input',
      ),
      (
        _bits([
          [1],
          [2]
        ], [
          1,
          1
        ], [
          1,
          3
        ], 1, version: 23),
        'OpenZL transform 63 requires version 24',
      ),
      (
        _bits(
            [List.filled(40000, 1), List.filled(40000, 1)], [1, 1], [2, 8], 4),
        'OpenZL output exceeds limit',
      ),
      // Merge sorted: runs that fit the values and the bits of the
      // bitsets, at most 64, each filled.
      (_merge([1], 1, [1], [2], 8), 'Invalid merged values'),
      (_merge([1], 1, [1], [9], 36), 'Invalid merged sizes'),
      (_merge([1], 1, [1], List.filled(9, 0), 0), 'Invalid merged sizes'),
      (
        _merge(List.filled(8, 0), 8, [1], List.filled(65, 0), 0),
        'Invalid merged sizes',
      ),
      (_merge([1], 1, [1], [0x80], 4), 'Truncated OpenZL frame'),
      (
        _merge([1], 1, [1], [0x80, 0x80, 0x80, 0x80, 0x10], 4),
        'Invalid merged sizes',
      ),
      (
        _graph([
          (10, [1], 1, 0),
          (10, [0], 1, 0),
          (43, [1], 0, 0),
          (9, [], 0, 0),
        ], [
          [1, 0],
          [1],
        ], 2),
        'Invalid transform input',
      ),
      (_merge([1, 1], 1, [1], [1], 4), 'Invalid transform input'),
      (
        _merge(List.filled(40000, 255), 1, List.filled(40000, 1),
            [0x90, 0xa7, 0x12], 4),
        'OpenZL output exceeds limit',
      ),
      (
        fromHex(openzlVectors.firstWhere((v) => v.$1 == 51 && v.$2 == 9).$5)
          ..[0] = 0xc8,
        'Merge sorted requires version 9',
      ),
      // Big-endian integers, from version 21.
      (
        _frame([
          (10, [1]),
          (14, [])
        ], [
          1,
          2
        ], 2, version: 20),
        'Big-endian integers require version 21',
      ),
      (
        _frame([
          (10, [1]),
          (13, []),
          (5, [])
        ], [
          1,
          2
        ], 2, version: 20),
        'Big-endian integers require version 21',
      ),
      (_frame([(14, [])], [1], 1), 'Invalid transform input'),
      (
        _frame([
          (10, [1]),
          (14, [])
        ], [
          1,
          2,
          3,
          4
        ], 2),
        'OpenZL output exceeds limit',
      ),
      // Muxed lengths: a header byte of split point and bias, two outputs,
      // and every long length used.
      (_mux([97], [1], [0], [], 1, header: []), 'Invalid muxed lengths header'),
      (
        _mux([97], [1], [0], [], 1, header: [9]),
        'Invalid muxed lengths header'
      ),
      (
        _mux([97], [1], [0], [], 1, header: [4, 0]),
        'Invalid muxed lengths header',
      ),
      (_mux([97], [1], [0x0f], [], 1), 'Invalid muxed lengths'),
      (_mux([97], [1], [0xf0], [], 1), 'Invalid muxed lengths'),
      (_mux([97], [1], [0], [1], 1), 'Invalid muxed lengths'),
      (_mux([97], [1], [0x0f], [], 1, width: 8), 'Invalid muxed lengths'),
      (_mux([97], [1], [0xf0], [], 1, width: 8), 'Invalid muxed lengths'),
      (_mux([97], [1], [0], _le64(1), 1, width: 8), 'Invalid muxed lengths'),
      (_graph(_muxNodes, _muxStored, 1), 'Invalid transform outputs'),
      (
        _graph(_muxNodes, _muxStored, 1, second: {1: 1}, outputs: 3),
        'Invalid transform outputs',
      ),
      (
        _graph(_muxNodes, _muxStored, 1, second: {0: 1, 1: 1}),
        'Unsupported OpenZL graph',
      ),
      (
        _graph(
            [
              (10, [0], 1, 0),
              ..._muxNodes.skip(1)
            ],
            _muxStored,
            1,
            second: {1: 1}),
        'Invalid transform input',
      ),
      (
        _graph(_muxNodes, _muxStored, 1, second: {1: 2}),
        'Invalid stream distance',
      ),
      (
        _mux([97], [], List.filled(9000, 0), [], 1, width: 8),
        'OpenZL output exceeds limit',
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
      // Fields: none, 64, a field of no bytes or of more than a block.
      for (final fields in [
        <int>[],
        List.filled(64, 1),
        [2, 0, 2],
        [1048577],
      ]) {
        expect(
          () => OpenZLEncoder(graph: OpenZLGraph.fields, fields: fields)
              .convert([1, 2]),
          throwsWith<ArgumentError>(
            'Invalid argument(s): Expected 1 to 63 fields of 1 byte or more',
          ),
        );
      }
      // Records of three bytes, a partial one, or past a block.
      for (final fields in [
        [1, 2],
        [524288, 524289],
      ]) {
        expect(
          () => OpenZLCodec(graph: OpenZLGraph.fields, fields: fields)
              .encode([1, 2, 3, 4]),
          throwsWith<ArgumentError>(
            'Invalid argument(s): Expected whole records of 1 to 1048576 bytes',
          ),
        );
      }
      for (final level in [0, 23]) {
        expect(
          () => OpenZLCodec(level: level).encode([1, 2]),
          throwsWith<ArgumentError>(
            'Invalid argument(s): Expected a level of 1 to 22',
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
    test('blocks hold as many transforms as the C decoder takes', () {
      // Conversions that only relabel the stream cost no work. The C
      // decoder takes 9,999 a block before version 20, and 19,999 from it.
      for (final (version, limit) in [(19, 10000), (20, 20000), (28, 20000)]) {
        expect(
          openzl.decode(_relabels(limit - 1, version: version)),
          [1, 2, 3, 4],
        );
        expect(
          () => openzl.decode(_relabels(limit, version: version)),
          throwsWith<FormatException>(
            'FormatException: Too many OpenZL transforms',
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
  test('a transpose split into one stream relabels it', () {
    // The C decoder accepts the frame.
    final frame = _graph(
      [(4, [], 0, 1), (5, [], 0, 0)],
      [
        [97, 98, 99],
      ],
      3,
    );
    expect(openzl.decode(frame), [97, 98, 99]);
  });
  test('the smallest entropy streams decode', () {
    // Two FSE states, read as ten bits and not advanced.
    expect(openzl.decode(_fse([0x10, 0x3f], [0, 4], [2, 2], 2)), [0, 0]);
    // Codes 0 and 1, read from the top bit down.
    expect(openzl.decode(_huffman([1, 1], [5], 2)), [0, 1]);
    expect(
      openzl.decode(
        _huffman([1, 1], [2, 0, 0, 0, 1, 0, 0, 0, 5], 4, wide: true),
      ),
      [0, 0, 1, 0],
    );
    expect(openzl.decode(_join(29, [10], [97, 98], 3)), [97, 98, 97]);
    expect(openzl.decode(_join(29, [], [97, 98], 0)), isEmpty);
  });
  test('the entropy format of versions before 15 decodes', () {
    expect(openzl.decode(_old(16, [], 0)), isEmpty);
    // Huffman blocks as long as their output are stored, of 1 byte constant.
    final abc = _old(16, [0x80, 0x31, 97, 98, 99], 3);
    expect(openzl.decode(abc), 'abc'.codeUnits);
    expect(openzl.decode(_old(16, [0x80, 0x12, 97], 5)), 'aaaaa'.codeUnits);
    // The C decoder ignores a header of transform 16.
    expect(openzl.decode(_old(16, [0x0a, 97], 1, header: [0])), [97]);
    final fse = _old(15, [0x01, 0x41, 0x10, 0x3f, 0, 4], 2);
    expect(openzl.decode(fse), [0, 0]);
    final wide = _old(17, [0, 0x61, 1, 2, 4, 3, 2, 1], 4, header: _wide);
    expect(openzl.decode(wide), [4, 3, 2, 1]);
    // A block of 16 constant blocks, the count continued in a varint.
    final blocks = [
      for (var i = 0; i < 16; i++) ...[0x0a, 97 + i]
    ];
    expect(
      openzl.decode(_old(16, [0x85, 1, ...blocks], 16)),
      'abcdefghijklmnop'.codeUnits,
    );
  });
  test('integers of the numeric transformer graph decode', () {
    // 64-bit ZigZag: 3, 2^32 and 2^32 + 1 become -2, 2^31 and -2^31 - 1.
    expect(
      openzl.decode(
        _numeric(3, [], 8, [..._u64(3, 0), ..._u64(0, 1), ..._u64(1, 1)], 24),
      ),
      [..._u64(-2, -1), ..._u64(0x80000000, 0), ..._u64(0x7fffffff, -1)],
    );
    // Divide-by at each width, with divisors of 2^32 + 5 and 2^35 + 1.
    expect(openzl.decode(_numeric(53, [3], 1, [1, 2, 85], 3)), [3, 6, 255]);
    expect(
      openzl.decode(
        _numeric(53, [0x80, 0x80, 4], 4, [..._le32(1), ..._le32(65535)], 8),
      ),
      [..._le32(65536), ..._le32(0xffff0000)],
    );
    expect(
      openzl.decode(
        _numeric(53, [0x85, 0x80, 0x80, 0x80, 0x10], 8, _u64(3, 0), 8),
      ),
      _u64(15, 3),
    );
    expect(
      openzl.decode(
        _numeric(53, [0x81, 0x80, 0x80, 0x80, 0x80, 1], 8, _u64(2, 0), 8),
      ),
      _u64(2, 16),
    );
    // A tenth varint byte gives only bit 63, as in the C library.
    expect(
      openzl.decode(
        _numeric(53, [...List.filled(9, 0xff), 0x7f], 8, _u64(1, 0), 8),
      ),
      _u64(-1, -1),
    );
    // Range packing: widened, plus a minimum whose sum may carry.
    final min = [8, ..._u64(0xffffff80, 1)];
    expect(
      openzl.decode(_numeric(35, min, 1, [1, 255], 16)),
      [..._u64(0xffffff81, 1), ..._u64(0x7f, 2)],
    );
    expect(
      openzl.decode(_numeric(35, [8], 2, [0x34, 0x12], 8)),
      _u64(0x1234, 0),
    );
    expect(
      openzl.decode(_numeric(35, [8, ..._u64(1, 0)], 8, _u64(-1, 0), 8)),
      _u64(0, 1),
    );
    expect(
      openzl.decode(_numeric(35, [8, ..._u64(2, 0)], 4, _le32(-1), 8)),
      _u64(1, 1),
    );
    expect(
      openzl.decode(_numeric(35, [2, 0xf0, 0xff], 1, [0x20], 2)),
      [0x10, 0],
    );
    expect(
      openzl.decode(_numeric(35, [4], 2, [0x34, 0x12], 4)),
      [0x34, 0x12, 0, 0],
    );
    expect(
      openzl.decode(_numeric(35, [4], 4, [1, 2, 3, 4], 4)),
      [1, 2, 3, 4],
    );
    // Sparse numbers: runs of 7 around a value, runs of zero, and a final
    // run of a 64-bit value whose header holds its two low bytes.
    expect(
      openzl.decode(_sparse([2, 0, 3, 0], 2, [0x34, 0x12], 2, [7], 12)),
      [7, 0, 7, 0, 0x34, 0x12, 7, 0, 7, 0, 7, 0],
    );
    expect(
      openzl.decode(_sparse([..._le32(1), ..._le32(0)], 4, [5, 6], 1, [], 3)),
      [0, 5, 6],
    );
    expect(
      openzl.decode(_sparse([5], 1, [], 8, [1, 2], 40)),
      [for (var i = 0; i < 5; i++) ..._u64(0x0201, 0)],
    );
  });
  test('PIVCO Huffman decodes', () {
    // One symbol reads no bits; two read only bitmaps.
    expect(openzl.decode(_pivco([0, 1], [], [5], 5)), [1, 1, 1, 1, 1]);
    expect(openzl.decode(_pivco([1, 1], [0x16], [5], 5)), [0, 1, 1, 0, 1]);
    // The root bitmap and its count of ones, then the bitmap of 1 and 2.
    expect(
      openzl.decode(_pivco(_three, [0x36, 1, 6], [6], 6)),
      [0, 1, 2, 0, 2, 1],
    );
    // Four codes of two bits make one flat leaf of 2-bit indices.
    expect(
      openzl.decode(_pivco([1, 1, 1, 1], [0x63, 3], [5], 5)),
      [3, 0, 2, 1, 3],
    );
    // A flat leaf of the four 3-bit codes beside two 2-bit codes.
    expect(
      openzl.decode(_pivco([2, 2, 1, 1, 1, 1], [0x1a, 3, 0x9c, 0, 2], [8], 8)),
      [2, 0, 5, 1, 0, 3, 4, 2],
    );
    // Blocks of 4 bytes; the C library ignores what follows the header.
    for (final header in [
      [6, 4],
      [6, 4, 9],
    ]) {
      expect(
        openzl.decode(_pivco(_three, [0x26, 2, 0x0b, 1], header, 6)),
        [0, 1, 2, 0, 2, 1],
      );
    }
    // An empty node still aligns to a byte.
    expect(openzl.decode(_pivco(_three, [0], [3], 3)), [0, 0, 0]);
    // Nothing to decode: any block size.
    expect(openzl.decode(_pivco([], [], [0], 0)), isEmpty);
    expect(
      openzl.decode(_pivco([], [], [0, ...List.filled(9, 0xff), 1], 0)),
      isEmpty,
    );
    // 256 weights.
    expect(
      openzl.decode(_pivco([...List.filled(255, 0), 1], [], [5], 5)),
      List.filled(5, 255),
    );
  });
  test('partitioned integers decode', () {
    // Offsets of 2, 3, 2 and 3 bits; unused bytes after them are ignored.
    for (final offsets in [
      [0x2e, 0],
      [0x2e, 0, 0xff],
    ]) {
      expect(
        openzl.decode(_partition([0, 1, 2, 1], offsets, _ranges, 8)),
        [12, 0, 17, 0, 23, 0, 14, 0],
      );
    }
    // The offsets preset, for 32-bit integers, ignoring what follows it.
    for (final header in [
      [6],
      [6, 0x99],
    ]) {
      expect(
        openzl.decode(
          _partition([0, 1, 5, 31], [0xcf, 255, 255, 255, 0x1f], header, 16),
        ),
        [1, 0, 0, 0, 3, 0, 0, 0, 39, 0, 0, 0, 255, 255, 255, 255],
      );
    }
    // The lengths preset for bytes, and the 16-bit preset.
    expect(
      openzl.decode(_partition([0, 15, 16, 17], [0x13, 0], [0x0c], 4)),
      [0, 15, 19, 33],
    );
    expect(
      openzl.decode(_partition([0, 1, 15], [0xfd, 255, 1], [0x15], 6)),
      [1, 0, 2, 0, 255, 255],
    );
    // Two partitions of 2^63 from zero, as 6-bit logarithms.
    expect(
      openzl.decode(
        _partition(
          [1, 0],
          [...List.filled(8, 255), 2, ...List.filled(7, 0)],
          [0xeb, 255, 0x1f],
          16,
        ),
      ),
      [...List.filled(8, 255), 5, 0, 0, 0, 0, 0, 0, 0],
    );
    // 33-bit offsets from 2^32 - 1 carry into the high half.
    expect(
      openzl.decode(
        _partition(
          [0, 0],
          [1, 0, 0, 0, 0xfe, 255, 255, 255, 3],
          [3, 255, 255, 255, 255, 15, 128, 128, 128, 128, 32],
          16,
        ),
      ),
      [0, 0, 0, 0, 1, 0, 0, 0, 0xfe, 255, 255, 255, 2, 0, 0, 0],
    );
    // One partition from 1 up to 2^64, of 64-bit offsets, for bytes.
    expect(
      openzl.decode(
        _partition([0], [0x41, 0, 0, 0, 0, 0, 0, 0], [0, 1, ..._max64], 1),
      ),
      [0x42],
    );
  });
  test('LZ sequences decode', () {
    List<int> text(String s) => s.codeUnits;
    // Integers of 2 bytes: a match, then one overlapping its own output.
    expect(
      openzl.decode(
        _lz(text('abc'), [3, 0, 1, 0], [3, 0, 0, 0], [2, 0, 4, 0], 9, width: 2),
      ),
      text('abcabbbbb'),
    );
    expect(
      openzl.decode(_lz(text('ab'), _le64(1), _le64(2), _le64(3), 5, width: 8)),
      text('abbbb'),
    );
    expect(
      openzl.decode(_lz(text('hello'), [], [], [], 5, width: 4)),
      text('hello'),
    );
    // An empty match still needs a valid offset.
    expect(openzl.decode(_lz(text('ab'), [1], [1], [0], 2)), text('ab'));
  });
  test('muxed lengths decode', () {
    List<int> text(String s) => s.codeUnits;
    // Split at 4 bits: three literals, then a match of two.
    expect(openzl.decode(_mux(text('abc'), [3], [0x23], [], 5)), text('abcab'));
    expect(
      openzl.decode(_mux(text('abxyz'), [1], [0x52], [], 10)),
      text('abbbbbbxyz'),
    );
    // Lengths at their largest add a long length, the literal one first.
    expect(
      openzl.decode(
        _mux(text('abcdefghijklmnopq'), [1], [0x0f], [2, 0], 17, width: 2),
      ),
      text('abcdefghijklmnopq'),
    );
    expect(
      openzl
          .decode(_mux(text('abcd'), [4], [0xf4], [1, 0, 0, 0], 20, width: 4)),
      text('abcd' * 5),
    );
    // Lengths wrap at their width: 15 + 2^64 - 14 is 1.
    expect(
      openzl.decode(
        _mux(text('a'), [1], [0xff], [..._below64(14), ..._le64(3)], 19,
            width: 8),
      ),
      text('a' * 19),
    );
    expect(
      openzl.decode(_mux(text('a'), [1], [241], [1], 1, header: [0xf0])),
      text('a'),
    );
    // Split at 8 bits: every match length is the bias, 3, plus a long one.
    expect(
      openzl.decode(_mux(text('ab'), [2], [2], [1], 6, header: [0x38])),
      text('ababab'),
    );
  });
  test('a transform that takes no header ignores one, as C does', () {
    final cases = <(Uint8List, List<int>)>[
      (
        _frame([
          (10, [1]),
          (9, [0])
        ], [
          1,
          2
        ], 2),
        [1, 2]
      ),
      (
        _frame([
          (6, [1]),
          (5, [0])
        ], [
          1,
          2
        ], 2),
        [1, 2]
      ),
      (
        _frame([
          (10, [0]),
          (7, [0]),
          (5, [])
        ], [
          1,
          2
        ], 2),
        [1, 2]
      ),
      (
        _frame([
          (6, [1]),
          (8, [0]),
          (9, [])
        ], [
          1,
          2
        ], 2),
        [1, 2]
      ),
      (
        _frame([
          (10, [1]),
          (13, [0]),
          (5, [])
        ], [
          1,
          2
        ], 2),
        [2, 1]
      ),
      (
        _frame([
          (10, [1]),
          (14, [0])
        ], [
          1,
          2
        ], 2),
        [2, 1]
      ),
      (
        _frame([
          (6, [2]),
          (2, [0]),
          (5, [])
        ], [
          1,
          2,
          3,
          4
        ], 4),
        [1, 3, 2, 4]
      ),
      (
        _frame([
          (10, [1]),
          (3, [0]),
          (9, [])
        ], [
          2,
          0,
          3,
          0
        ], 4),
        [1, 0, 0xfe, 0xff],
      ),
      (_quantize([0], [], header: [0]), [1, 0, 0, 0]),
      (
        _graph([
          (4, [0], 0, 2),
          (5, [], 0, 0)
        ], [
          [1],
          [2],
        ], 2),
        [2, 1],
      ),
      (
        _graph([
          (30, [0], 0, 0),
          (5, [], 0, 0)
        ], [
          [1],
          [2],
        ], 2),
        [2, 1],
      ),
      (
        _graph([
          (40, [0], 0, 2)
        ], [
          [1],
          [2],
        ], 2),
        [2, 1],
      ),
      (
        _struct(
            [
              [1],
              [2],
            ],
            [1, 1],
            2,
            header: [0]),
        [1, 2],
      ),
      (
        _graph([
          (10, [0], 1, 0),
          (10, [1], 1, 0),
          (37, [0], 0, 0),
          (9, [], 0, 0),
        ], [
          [0, 1],
          [1, 0, 2, 0],
        ], 4),
        [1, 0, 2, 0],
      ),
    ];
    for (final (frame, out) in cases) {
      expect(openzl.decode(frame), out);
    }
  });

  test('deconstructed floats decode', () {
    // -1.0 as float32, a bfloat16 of sign, exponent 128 and fraction 1,
    // and float16 1.125.
    expect(
      openzl.decode(_floats([1, 0, 0], 3, [127], [0], 4)),
      [0, 0, 0x80, 0xbf],
    );
    expect(openzl.decode(_floats([3], 1, [128], [1], 2)), [1, 0xc0]);
    expect(openzl.decode(_floats([0, 1], 2, [15], [2], 2)), [0x80, 0x3c]);
    // The C decoder ORs in the unused bits of float16, so this does too.
    expect(
      openzl.decode(_floats([255, 255], 2, [255], [2], 2)),
      [255, 255],
    );
  });

  test('bit splits decode', () {
    final cases = <(Uint8List, List<int>)>[
      // 4 low bits and the 12 that fill 16, or 4 and 3 of 32.
      (
        _bits([
          [1, 2],
          [0x34, 0x12, 0, 1],
        ], [
          1,
          2
        ], [
          2,
          4
        ], 4),
        [0x41, 0x23, 0x02, 0x10],
      ),
      (
        _bits([
          [5, 6],
          [7, 8],
        ], [
          1,
          1
        ], [
          4,
          3,
          5
        ], 8),
        [0x3d, 0, 0, 0, 0x46, 0, 0, 0],
      ),
      // Values are not masked to their fields.
      (
        _bits([
          [0xff],
          [0x1f],
        ], [
          1,
          1
        ], [
          1,
          3
        ], 1),
        [0xff],
      ),
      (
        _bits([
          [1],
          [2],
        ], [
          1,
          1
        ], [
          1,
          3
        ], 1),
        [0x11],
      ),
      // 64-bit integers: 40 and 24 bits, 20 and 44, and 8, 30 and 26.
      (
        _bits([
          [1, 2, 3, 4, 5, 0, 0, 0],
          [0xff, 0xff, 0xff, 0],
        ], [
          8,
          4
        ], [
          8,
          40
        ], 8),
        [1, 2, 3, 4, 5, 0xff, 0xff, 0xff],
      ),
      (
        _bits([
          [0xff, 0xff, 0xff, 0xff],
          [1, 2, 3, 4, 5, 6, 7, 8],
        ], [
          4,
          8
        ], [
          8,
          20
        ], 8),
        [0xff, 0xff, 0xff, 0xff, 0x30, 0x40, 0x50, 0x60],
      ),
      (
        _bits([
          [0xab],
          [0xff, 0xff, 0xff, 0xff],
          [0xff, 0xff, 0xff, 0xff],
        ], [
          1,
          4,
          4
        ], [
          8,
          8,
          30
        ], 8),
        [0xab, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff],
      ),
      // One field: 9 bits of 16, or all 32.
      (
        _bits([
          [0x34, 0x12]
        ], [
          2
        ], [
          2,
          9
        ], 2),
        [0x34, 0x12]
      ),
      (
        _bits([
          [1, 2, 3, 4]
        ], [
          4
        ], [
          4
        ], 4),
        [1, 2, 3, 4]
      ),
    ];
    for (final (frame, out) in cases) {
      expect(openzl.decode(frame), out);
    }
  });

  test('merged sorted runs decode', () {
    final cases = <(Uint8List, List<int>)>[
      // Two runs of two, a value in both.
      (_merge([3, 1, 2], 1, [10, 20, 30], [2, 2], 16), [10, 20, 10, 30]),
      // Bits of a full run, and past the last run, are ignored.
      (_merge([1, 1, 1], 1, [1, 2, 3], [2], 8), [1, 2]),
      (_merge([0xff], 1, [7], [1], 4), [7]),
      // No runs, and an empty one.
      (_merge([1], 1, [7], [], 0), []),
      (_merge([2], 1, [9], [0, 1], 4), [9]),
      // 64 runs, and the bits at 32, 8 and 31 of wider bitsets.
      (
        _merge(List.filled(8, 255), 8, [5], List.filled(64, 1), 256),
        [for (var i = 0; i < 64; i++) 5],
      ),
      (
        _merge(
            [0, 0, 0, 0, 1, 0, 0, 0], 8, [5], List.filled(33, 0)..[32] = 1, 4),
        [5],
      ),
      (_merge([0, 1], 2, [6], [0, 0, 0, 0, 0, 0, 0, 0, 1], 4), [6]),
      (_merge([0, 0, 0, 0x80], 4, [7], List.filled(32, 0)..[31] = 1, 4), [7]),
    ];
    for (final (frame, values) in cases) {
      expect(openzl.decode(frame), [for (final v in values) ..._le32(v)]);
    }
  });

  test('split by struct decodes', () {
    expect(
      openzl.decode(_struct([
        [3, 4, 5, 6],
        [1, 2]
      ], [
        2,
        1
      ], 6)),
      [3, 4, 1, 5, 6, 2],
    );
    expect(
      openzl.decode(_struct([
        [1, 2],
        [3, 4, 5, 6]
      ], [
        1,
        2
      ], 6)),
      [1, 3, 4, 2, 5, 6],
    );
  });

  test('big-endian integers decode', () {
    const bytes = [1, 2, 3, 4, 5, 6, 7, 8];
    for (final (log, out) in const [
      (0, bytes),
      (1, [2, 1, 4, 3, 6, 5, 8, 7]),
      (2, [4, 3, 2, 1, 8, 7, 6, 5]),
      (3, [8, 7, 6, 5, 4, 3, 2, 1]),
    ]) {
      expect(
          openzl.decode(_frame([
            (10, [log]),
            (14, [])
          ], bytes, 8)),
          out);
      expect(
        openzl.decode(_frame([
          (10, [log]),
          (13, []),
          (5, [])
        ], bytes, 8)),
        out,
      );
    }
  });

  test('sentinel values decode', () {
    // The largest value is the default sentinel.
    expect(
      openzl.decode(_sentinel([1, 255, 3], 1, [0x34, 0x12], 2, [], 6)),
      [1, 0, 0x34, 0x12, 3, 0],
    );
    expect(
        openzl.decode(_sentinel([7, 2, 7], 1, [9, 8], 1, [7], 3)), [9, 2, 8]);
    expect(
      openzl.decode(
        _sentinel(
            [...List.filled(8, 255), ..._le64(5)], 8, _le64(6), 8, [], 16),
      ),
      [..._le64(6), ..._le64(5)],
    );
    expect(
      openzl.decode(
        _sentinel([0, 1, 1, 0], 2, [0x70, 0x11, 1, 0], 4, [0x80, 2], 8),
      ),
      [0x70, 0x11, 1, 0, 1, 0, 0, 0],
    );
    expect(
      openzl.decode(_sentinel([5, 0, 0, 0], 4, [], 8, [6], 8)),
      _le64(5),
    );
    // A sentinel of 2^40.
    expect(
      openzl.decode(
        _sentinel(_le64(0x10000000000), 8, _le64(9), 8,
            [128, 128, 128, 128, 128, 32], 8),
      ),
      _le64(9),
    );
  });
  test('bits past the last transform in the output bitmap are ignored', () {
    final frame = _graph(
      [
        (10, [0], 0, 0),
        (9, [], 0, 0)
      ],
      [
        [1, 2],
      ],
      2,
      padding: 0x80,
    );
    expect(openzl.decode(frame), [1, 2]);
  });
  test('a block of over 1024 streams decodes', () {
    // Three constants, the last written 1024 streams on, then a split of
    // the 1025 streams after them: 11-bit distances, one across 3 bytes.
    final frame = _graph(
      [
        (44, [1], 0, 0),
        (44, [1], 0, 0),
        (44, [1], 1024, 0),
        (40, [], 0, 1025)
      ],
      [
        [200],
        for (var k = 0; k < 1024; k++) [k & 255],
      ],
      1025,
    );
    expect(openzl.decode(frame), [
      200,
      for (var k = 1023; k >= 0; k--) k & 255,
    ]);
  });
  test('tokens of bytes decode', () {
    final frame = _tokens([97, 98], [1, 0, 1], 3, alphabetNode: (10, [0]));
    expect(openzl.decode(frame), [98, 97, 98]);
  });
  test('tokens of 3-byte records decode', () {
    final frame = _tokens(
      [97, 98, 99, 100, 101, 102],
      [1, 0, 1],
      9,
      id: 36,
      alphabetNode: (6, [3]),
    );
    expect(openzl.decode(frame), [100, 101, 102, 97, 98, 99, 100, 101, 102]);
  });
  test('an n-way split with no segments is empty', () {
    expect(openzl.decode(_graph([(40, [], 0, 0)], [], 0)), isEmpty);
    expect(
      openzl.decode(_graph([
        (48, [4], 0, 0),
        (9, [], 0, 0)
      ], [], 0)),
      isEmpty,
    );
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
