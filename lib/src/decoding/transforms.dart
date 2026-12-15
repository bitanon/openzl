// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../algorithms/bit_split.dart';
import '../algorithms/constant.dart';
import '../algorithms/delta.dart';
import '../algorithms/divide_by.dart';
import '../algorithms/endian.dart';
import '../algorithms/field_lz.dart';
import '../algorithms/float.dart';
import '../algorithms/fse.dart';
import '../algorithms/huffman.dart';
import '../algorithms/legacy_entropy.dart';
import '../algorithms/lz.dart';
import '../algorithms/lz4.dart';
import '../algorithms/merge_sorted.dart';
import '../algorithms/partition.dart';
import '../algorithms/pivco.dart';
import '../algorithms/quantize.dart';
import '../algorithms/range_pack.dart';
import '../algorithms/sentinel.dart';
import '../algorithms/sparse.dart';
import '../algorithms/tokenize.dart';
import '../algorithms/transpose.dart';
import '../algorithms/unpack.dart';
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/reader.dart';

/// Undoes a constant: [data], one element of [width] bytes, repeated as
/// many times as [header] says.
Uint8List restoreConstant(
  Uint8List data,
  Uint8List header,
  int width,
  int version,
  int limit,
) {
  if (version < 11) {
    throw const FormatException('Constant requires version 11');
  }
  return expandConstant(data, headerValue(header), width, limit);
}

/// Undoes LZ4. [header] holds the original size.
Uint8List restoreLz4(Uint8List data, Uint8List header, int version, int limit) {
  if (version < 23) {
    throw const FormatException('LZ4 requires version 23');
  }
  final size = headerValue(header);
  checkOutputSize(size, limit);
  return decompressLz4(data, size);
}

/// Undoes Zstandard, transform [id]. [data] starts with the element width.
/// Returns the bytes and their width.
(Uint8List, int) restoreZstd(Uint8List data, int id, int version, int limit) {
  final fixed = id == TransformId.zstdFixed;
  if (fixed && version > 10) {
    throw const FormatException('Obsolete Zstandard transform');
  }
  final r = ByteReader(data);
  final width = r.varint();
  if (width == 0 || (!fixed && width != 1)) {
    throw const FormatException('Invalid Zstandard width');
  }
  return (decodeZstd(r, version, limit), width);
}

/// Undoes Field LZ on records of [width] bytes: [inputs] holds the literals,
/// tokens, offsets and extra literal and match lengths. [header] bounds
/// the number of records, which are allocated and charged to [budget]
/// up front.
Uint8List restoreFieldLz(
  List<Uint8List> inputs,
  Uint8List header,
  int width,
  int limit,
  WorkBudget budget,
) {
  final r = ByteReader(header);
  final capacity = r.varint();
  if (r.pos != header.length) {
    throw const FormatException('Invalid transform parameter');
  }
  checkOutputSize(capacity * width, limit);
  budget.charge(capacity * width);
  return decodeFieldLz(
    inputs[0],
    inputs[1],
    inputs[2],
    inputs[3],
    inputs[4],
    width,
    capacity,
  );
}

/// Undoes quantization, transform [id]: rebuilds 32-bit integers from
/// their [codes] and [extra] bits.
Uint8List restoreQuantize(
  Uint8List codes,
  Uint8List extra,
  int id,
  int limit,
) {
  checkOutputSize(codes.length * 4, limit);
  return dequantize(codes, extra, id == TransformId.quantizeLengths);
}

/// Undoes flatpack: the [packed] indices into the [alphabet] of bytes.
Uint8List restoreFlatpack(Uint8List alphabet, Uint8List packed, int limit) {
  if (alphabet.length > 256) {
    throw const FormatException('Invalid flatpack');
  }
  checkOutputSize(flatpackCount(alphabet.length, packed), limit);
  return unflatpack(alphabet, packed);
}

/// Undoes tokenization: the [indices], integers of [indexWidth] bytes,
/// into the [alphabet] of elements of [width] bytes.
Uint8List restoreTokenize(
  Uint8List alphabet,
  int width,
  Uint8List indices,
  int indexWidth,
  int limit,
) {
  checkOutputSize(indices.length ~/ indexWidth * width, limit);
  return untokenize(alphabet, width, indices, indexWidth);
}

/// Joins the [segments] of a stream.
Uint8List restoreSegments(List<Uint8List> segments, int limit) {
  var size = 0;
  for (final segment in segments) {
    size += segment.length;
  }
  checkOutputSize(size, limit);
  final out = Uint8List(size);
  var p = 0;
  for (final segment in segments) {
    out.setRange(p, p += segment.length, segment);
  }
  return out;
}

/// The element width in the [header] of an n-way split with no segments,
/// a varint.
int restoreSegmentWidth(Uint8List header) {
  final r = ByteReader(header);
  final width = r.varint();
  if (r.pos != header.length || width == 0) {
    throw const FormatException('Invalid transform parameter');
  }
  return width;
}

/// Undoes a split of records into [columns], one per byte position.
Uint8List restoreSplit(List<Uint8List> columns, int limit) {
  checkOutputSize(columns[0].length * columns.length, limit);
  return joinColumns(columns);
}

/// Undoes a split of records into [fields], streams of values of [widths]
/// bytes each, one value per record.
Uint8List restoreFields(List<Uint8List> fields, List<int> widths, int limit) {
  final count = fields[0].length ~/ widths[0];
  var size = 0;
  for (var f = 0; f < fields.length; f++) {
    if (fields[f].length != count * widths[f]) {
      throw const FormatException('Invalid split streams');
    }
    size += widths[f];
  }
  checkOutputSize(count * size, limit);
  return joinFields(fields, widths, count, size);
}

/// Undoes float deconstruction: rebuilds floats from their [signs] and
/// fractions, records of [width] bytes, and their [exponents]. [header] is
/// the float type. Returns the floats and their width.
(Uint8List, int) restoreFloats(
  Uint8List signs,
  int width,
  Uint8List exponents,
  Uint8List header,
  int limit,
) {
  if (header.length != 1 || header[0] > 2) {
    throw const FormatException('Invalid float type');
  }
  final type = header[0];
  if (width != const [3, 1, 2][type] ||
      signs.length != exponents.length * width) {
    throw const FormatException('Invalid transform input');
  }
  final outWidth = type == 0 ? 4 : 2;
  checkOutputSize(exponents.length * outWidth, limit);
  return (joinFloats(signs, exponents, type), outWidth);
}

/// Undoes a bit split: joins [fields], integers of [widths] bytes, into
/// integers of the width [header] gives, with the bits of each field.
/// Returns the integers and their width.
(Uint8List, int) restoreBits(
  List<Uint8List> fields,
  List<int> widths,
  Uint8List header,
  int limit,
) {
  if (header.isEmpty || !const [1, 2, 4, 8].contains(header[0])) {
    throw const FormatException('Invalid bit split header');
  }
  final outWidth = header[0], total = 8 * outWidth;
  final bits = <int>[];
  var sum = 0;
  for (var i = 1; i < header.length && sum <= total; i++) {
    final b = header[i];
    if (b == 0) {
      throw const FormatException('Invalid bit split header');
    }
    bits.add(b);
    sum += b;
  }
  // The last field may be left out when the fields fill the integers.
  if (sum > total ||
      fields.length != bits.length &&
          (fields.length != bits.length + 1 || sum == total)) {
    throw const FormatException('Invalid bit split header');
  }
  if (fields.length > bits.length) {
    bits.add(total - sum);
  }
  final count = fields[0].length ~/ widths[0];
  for (var f = 0; f < fields.length; f++) {
    if (widths[f] != bitFieldWidth(bits[f]) ||
        fields[f].length != count * widths[f]) {
      throw const FormatException('Invalid transform input');
    }
  }
  checkOutputSize(count * outWidth, limit);
  return (joinBits(fields, widths, bits, count, outWidth), outWidth);
}

/// Undoes merge sorted: splits [merged], 32-bit values, into the runs
/// whose sizes [header] lists as varints, following [bitsets], integers of
/// [width] bytes, one per value.
Uint8List restoreMerged(
  Uint8List bitsets,
  int width,
  Uint8List merged,
  Uint8List header,
  int version,
  int limit,
) {
  if (version < 9) {
    throw const FormatException('Merge sorted requires version 9');
  }
  final count = merged.length >>> 2;
  if (bitsets.length != count * width) {
    throw const FormatException('Invalid transform input');
  }
  final r = ByteReader(header), sizes = <int>[];
  var total = 0;
  while (r.pos < header.length) {
    final (lo, hi) = r.varint64();
    // At most one run per bit, each no longer than the values.
    if (hi != 0 || sizes.length == 8 * width) {
      throw const FormatException('Invalid merged sizes');
    }
    sizes.add(lo);
    total += lo;
  }
  if (total > 8 * width * count) {
    throw const FormatException('Invalid merged sizes');
  }
  checkOutputSize(4 * total, limit);
  return unmergeSorted(bitsets, width, merged, sizes, total);
}

/// Undoes a conversion to big-endian integers of [width] bytes.
Uint8List restoreBigEndian(Uint8List data, int width, int limit) {
  if (width == 1) {
    return data;
  }
  checkOutputSize(data.length, limit);
  return swapBytes(data, width);
}

/// Throws [FormatException] if a frame of [version] cannot hold FSE or
/// Huffman.
void checkEntropyVersion(int version) {
  if (version < 15) {
    throw const FormatException('Entropy coding requires version 15');
  }
}

/// Undoes FSE: decodes the bytes in [bits] with the normalized [counts].
/// [header] holds the number of states and of bytes.
Uint8List restoreFse(
  Uint8List counts,
  Uint8List bits,
  Uint8List header,
  int limit,
) {
  final (states, size) = _entropyHeader(header, 1, limit);
  if (states != 2 && states != 4) {
    throw const FormatException('Invalid entropy header');
  }
  return decodeFse(counts, bits, states, size);
}

/// Reads FSE normalized counts from [data] as 16-bit integers.
Uint8List restoreFseCounts(Uint8List data) {
  final counts = readFseCounts(data);
  final out = Uint8List(2 * counts.length);
  for (var i = 0; i < counts.length; i++) {
    out[2 * i] = counts[i];
    out[2 * i + 1] = counts[i] >> 8;
  }
  return out;
}

/// Undoes Huffman, transform [id]: decodes bytes, or 16-bit symbols, from
/// [bits] with the [weights] of their codes. [header] holds the number of
/// streams and of symbols. The table is charged to [budget].
Uint8List restoreHuffman(
  Uint8List weights,
  Uint8List bits,
  Uint8List header,
  int id,
  int limit,
  WorkBudget budget,
) {
  final wide = id == TransformId.huffmanStruct;
  final (flags, size) = _entropyHeader(header, wide ? 2 : 1, limit);
  final table = HuffmanTable(weights, wide: wide);
  budget.charge(table.bits.length);
  final four = flags & 1 != 0;
  return wide
      ? decodeHuffman16(table, bits, size, four)
      : decodeHuffman(table, bits, size, four);
}

/// Undoes partitioning: rebuilds integers from their [buckets] and the
/// [offsets] in them, as [header] describes. Returns the bytes and their
/// width.
(Uint8List, int) restorePartition(
  Uint8List buckets,
  Uint8List offsets,
  Uint8List header,
  int limit,
) {
  final parts = readPartitions(header);
  checkOutputSize(buckets.length * parts.width, limit);
  return (unpartition(buckets, offsets, parts), parts.width);
}

/// Undoes PIVCO Huffman: decodes bytes from [bits] with the [weights] of
/// their codes. [header] holds the number of bytes, then the block size
/// if any; the C library ignores what follows. The two block buffers are
/// charged to [budget].
Uint8List restorePivco(
  Uint8List weights,
  Uint8List bits,
  Uint8List header,
  int version,
  int limit,
  WorkBudget budget,
) {
  if (version < 27) {
    throw const FormatException('PIVCO Huffman requires version 27');
  }
  final r = ByteReader(header);
  final size = r.varint();
  var block = size;
  if (r.pos != header.length) {
    final (lo, hi) = r.varint64();
    if (lo == 0 && hi == 0) {
      throw const FormatException('Invalid PIVCO Huffman header');
    }
    block = hi != 0 || lo > pivcoMaxBlock ? pivcoMaxBlock + 1 : lo;
  }
  if (weights.length > 256 || (size == 0) != weights.isEmpty) {
    throw const FormatException('Invalid PIVCO Huffman');
  }
  checkOutputSize(size, limit);
  if (size == 0) {
    if (bits.isNotEmpty) {
      throw const FormatException('Invalid PIVCO Huffman');
    }
    return Uint8List(0);
  }
  if (block > pivcoMaxBlock) {
    throw const FormatException('Invalid PIVCO Huffman header');
  }
  budget.charge(2 * (size < block ? size : block));
  return decodePivco(weights, bits, size, block);
}

/// Undoes the FSE or Huffman of a frame of [version] before 15, transform
/// [id], as [header] describes. Returns the bytes and their width, which
/// is a record width for records. The tables are charged to [budget].
(Uint8List, int) restoreLegacyEntropy(
  Uint8List data,
  Uint8List header,
  int id,
  int version,
  int limit,
  WorkBudget budget,
) {
  if (version > 14) {
    throw FormatException('Unsupported OpenZL transform $id');
  }
  var states = 2, width = 1, coded = 1;
  if (id == TransformId.legacyFse && header.isNotEmpty) {
    states = header[0];
    if (header.length != 1 || (states != 2 && states != 4)) {
      throw const FormatException('Invalid entropy header');
    }
  } else if (id == TransformId.legacyHuffmanStruct) {
    // Whether the records were transposed into bytes, then their width.
    if (header.length < 2) {
      throw const FormatException('Invalid entropy header');
    }
    final r = ByteReader(header)..pos = 1;
    width = r.varint();
    if (width == 0 || r.pos != header.length) {
      throw const FormatException('Invalid entropy header');
    }
    if (version >= 11 && width > 2) {
      throw const FormatException('Invalid element width');
    }
    coded = header[0] != 0 ? 1 : width;
  }
  final out = decodeLegacyEntropy(data, coded, states, limit, budget);
  if (out.length % width != 0) {
    throw const FormatException('Invalid element width');
  }
  return (out, width);
}

// The header of FSE and Huffman: a byte of flags, then the number of
// elements of [width] bytes, little-endian in up to 8 bytes, at least 2.
(int, int) _entropyHeader(Uint8List header, int width, int limit) {
  if (header.length < 2 || header.length > 9) {
    throw const FormatException('Invalid entropy header');
  }
  var size = 0;
  for (var i = header.length - 1; i > 0; i--) {
    size = size * 256 + header[i];
    checkOutputSize(size * width, limit);
  }
  if (size < 2) {
    throw const FormatException('Invalid entropy header');
  }
  return (header[0], size);
}

/// Undoes bit packing, transform [id], as [header] describes. Returns the
/// bytes and their width.
(Uint8List, int) restoreBitpack(
  Uint8List data,
  Uint8List header,
  int id,
  int limit,
) {
  if (header.isEmpty || header.length > 2) {
    throw const FormatException('Invalid bitpack header');
  }
  final width = 1 << (header[0] >>> 6);
  if (id == TransformId.packBytes && width != 1) {
    throw const FormatException('Invalid byte packing width');
  }
  return (unpack(data, header, width, limit), width);
}

/// Undoes a transposition of [data], elements of [width] bytes. Returns the
/// bytes and their new width: the number of elements.
(Uint8List, int) restoreTranspose(Uint8List data, int width, int limit) {
  checkOutputSize(data.length, limit);
  if (data.isEmpty) {
    return (data, width);
  }
  final records = transposeBytes(data, width);
  return (records, records.length ~/ width);
}

/// Undoes delta on integers of [width] bytes. From version 13 [header]
/// holds the first integer.
Uint8List restoreDelta(
  Uint8List data,
  Uint8List header,
  int width,
  int version,
  int limit,
) {
  final first = version >= 13 && (header.isNotEmpty || data.isNotEmpty);
  if (header.length != (first ? width : 0)) {
    throw const FormatException('Invalid delta header');
  }
  checkOutputSize(data.length + header.length, limit);
  return undoDelta(data, width, header);
}

/// Undoes range packing of [data], integers of [width] bytes. [header]
/// holds the original width, then the minimum, little-endian in as many
/// bytes, if not zero. Returns the bytes and their width.
(Uint8List, int) restoreRangePack(
  Uint8List data,
  int width,
  Uint8List header,
  int limit,
) {
  final target = header.isEmpty ? 0 : header[0];
  if (target < width ||
      target & (target - 1) != 0 ||
      target > 8 ||
      (header.length > 1 && header.length != target + 1)) {
    throw const FormatException('Invalid range pack header');
  }
  var lo = 0, hi = 0;
  for (var i = header.length - 1; i > 0; i--) {
    if (i > 4) {
      hi = hi * 256 + header[i];
    } else {
      lo = lo * 256 + header[i];
    }
  }
  checkOutputSize(data.length ~/ width * target, limit);
  return (unpackRange(data, width, target, lo, hi), target);
}

/// Undoes division of [data], integers of [width] bytes, by the divisor
/// in [header], a varint of up to 64 bits.
Uint8List restoreDivideBy(
  Uint8List data,
  int width,
  Uint8List header,
  int version,
  int limit,
) {
  if (version < 16) {
    throw const FormatException('Divide-by requires version 16');
  }
  if (header.isEmpty) {
    throw const FormatException('Invalid divisor');
  }
  // The C decoder ignores bytes after the divisor.
  final (lo, hi) = ByteReader(header).varint64();
  checkOutputSize(data.length, limit);
  return multiplyBack(data, width, lo, hi);
}

/// Undoes sparse coding: [distances], integers of [distanceWidth] bytes,
/// and [values], of [width] bytes. [header] holds the low bytes of the
/// repeated value.
Uint8List restoreSparse(
  Uint8List distances,
  int distanceWidth,
  Uint8List values,
  int width,
  Uint8List header,
  int version,
  int limit,
) {
  if (version < 26) {
    throw const FormatException('Sparse numbers require version 26');
  }
  final runs = sparseDistances(distances, distanceWidth);
  final literals = values.length ~/ width;
  if (distanceWidth == 8 ||
      header.length > width ||
      (runs.length != literals && runs.length != literals + 1)) {
    throw const FormatException('Invalid sparse numbers');
  }
  final count = sparseCount(runs, literals);
  checkOutputSize(count * width, limit);
  return unsparse(runs, values, width, header, count);
}

/// Undoes the sentinel transform: widens [values], integers of [width]
/// bytes, to the [outWidth] bytes of [exceptions], each of which replaces
/// a value equal to the sentinel. [header], if not empty, holds the
/// sentinel; it defaults to the largest value of [width] bytes.
Uint8List restoreSentinel(
  Uint8List values,
  int width,
  Uint8List exceptions,
  int outWidth,
  Uint8List header,
  int version,
  int limit,
) {
  if (version < 24) {
    throw const FormatException('Sentinel requires version 24');
  }
  var lo = switch (width) { 1 => 0xff, 2 => 0xffff, _ => 0xffffffff };
  var hi = width == 8 ? 0xffffffff : 0;
  if (header.isNotEmpty) {
    // The C decoder ignores bytes after the sentinel.
    final (low, high) = ByteReader(header).varint64();
    if (width < 8 && (high != 0 || low > lo)) {
      throw const FormatException('Invalid sentinel');
    }
    lo = low;
    hi = high;
  }
  if (width > outWidth) {
    throw const FormatException('Invalid sentinel');
  }
  checkOutputSize(values.length ~/ width * outWidth, limit);
  return unsentinel(values, width, exceptions, outWidth, lo, hi);
}

/// Undoes LZ: [literals], then [offsets], [literalLengths] and
/// [matchLengths], integers of [offsetWidth], [literalWidth] and
/// [matchWidth] bytes, one per sequence. [header] holds the number of
/// bytes.
Uint8List restoreLz(
  Uint8List literals,
  Uint8List offsets,
  int offsetWidth,
  Uint8List literalLengths,
  int literalWidth,
  Uint8List matchLengths,
  int matchWidth,
  Uint8List header,
  int version,
  int limit,
) {
  if (version < 24) {
    throw const FormatException('LZ requires version 24');
  }
  final r = ByteReader(header);
  final size = r.varint();
  final count = offsets.length ~/ offsetWidth;
  if (r.pos != header.length ||
      literalLengths.length ~/ literalWidth != count ||
      matchLengths.length ~/ matchWidth != count) {
    throw const FormatException('Invalid LZ sequences');
  }
  checkOutputSize(size, limit);
  return decodeLz(
    literals,
    lzValues(offsets, offsetWidth),
    lzValues(literalLengths, literalWidth),
    lzValues(matchLengths, matchWidth),
    size,
  );
}

/// Undoes muxed lengths: splits the bytes of [muxed] and the [long]
/// integers of [width] bytes into literal and match lengths, as
/// [unmuxLengths] does. [header] holds the split point in its low four
/// bits and the match length bias in its high four.
(Uint8List, Uint8List) restoreMuxLengths(
  Uint8List muxed,
  Uint8List long,
  int width,
  Uint8List header,
  int limit,
) {
  if (header.length != 1 || header[0] & 15 > 8) {
    throw const FormatException('Invalid muxed lengths header');
  }
  checkOutputSize(muxed.length * width, limit);
  return unmuxLengths(muxed, long, width, header[0] & 15, header[0] >>> 4);
}

/// Undoes ZigZag on integers of [width] bytes.
Uint8List restoreZigzag(Uint8List data, int width, int limit) {
  checkOutputSize(data.length, limit);
  return undoZigzag(data, width);
}
