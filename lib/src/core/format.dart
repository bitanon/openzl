// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// See src/openzl/common/wire_format.h in meta/openzl.

/// A frame starts with this number plus its version, as a little-endian
/// 32-bit integer.
const magic = 0xd7b1a5c0;

/// The frame version the encoder writes, and the newest the decoder reads.
const formatVersion = 28;

/// The largest block the encoder writes, in bytes.
const blockSize = 1 << 20;

/// Bytes needed for [count] consecutive fields of [bits] bits each.
int packedSize(int count, int bits) => (count * bits + 7) ~/ 8;

/// Standard OpenZL transform IDs, named for what they do when encoding.
abstract final class TransformId {
  /// Replaces each integer with its difference from the previous one.
  static const delta = 1;

  /// Groups the bytes of fixed-width records by position.
  static const transpose = 2;

  /// Maps signed integers to unsigned ones: 0, -1, 1, -2 to 0, 1, 2, 3.
  static const zigzag = 3;

  /// Splits fixed-width records into one stream per byte position, from
  /// version 11. The streams are variable inputs, one per byte.
  static const transposeSplit = 4;

  /// Converts serial bytes to fixed-width records.
  static const toStruct = 5;

  /// Converts fixed-width records to serial bytes; its header is the width.
  static const fromStruct = 6;

  /// Converts fixed-width records to integers.
  static const structToNum = 7;

  /// Converts integers to fixed-width records.
  static const numToStruct = 8;

  /// Converts serial bytes to little-endian integers.
  static const toNum = 9;

  /// Converts integers to serial bytes; its header is log2 of the width.
  static const fromNum = 10;

  /// Converts fixed-width records to big-endian integers, from version 21.
  static const structToNumBigEndian = 13;

  /// Converts serial bytes to big-endian integers, from version 21.
  static const toNumBigEndian = 14;

  /// Codes serial bytes with FSE, up to version 14; its header, if any, is
  /// the number of interleaved states.
  static const legacyFse = 15;

  /// Codes serial bytes with Huffman, up to version 14; a header is
  /// ignored, as the C decoder does.
  static const legacyHuffman = 16;

  /// Codes fixed-width records with Huffman, up to version 14; its header
  /// says whether they were transposed, then gives their width.
  static const legacyHuffmanStruct = 17;

  /// Narrows integers by writing the rare wide ones as a sentinel value
  /// and storing them apart, from version 24; its header is the sentinel,
  /// if not the largest narrow value.
  static const sentinel = 18;

  /// Splits bytes into literals and matches of earlier bytes, in streams
  /// of literals, offsets, literal lengths and match lengths, from version
  /// 24; its header is the number of bytes.
  static const lz = 19;

  /// Compresses serial bytes with Zstandard.
  static const zstd = 22;

  /// Compresses fixed-width records with Zstandard, up to version 10.
  static const zstdFixed = 23;

  /// Splits fixed-width records into literals and matches of earlier
  /// records, in five streams; its header bounds the number of records.
  static const fieldLz = 24;

  /// Splits 32-bit offsets into a code per value, its bit length, and a
  /// stream of the bits below the top one.
  static const quantizeOffsets = 25;

  /// Splits 32-bit lengths into a code per value and a stream of extra
  /// bits; values below 16 are their own code.
  static const quantizeLengths = 26;

  /// Packs bytes in fewer bits.
  static const packBytes = 27;

  /// Packs integers in fewer bits.
  static const packInts = 28;

  /// Replaces bytes with their index in an alphabet of the bytes present,
  /// packed in as few bits as the alphabet needs.
  static const flatpack = 29;

  /// Splits 2-byte records into one stream per byte position.
  static const transposeSplit2 = 30;

  /// Splits 4-byte records into one stream per byte position.
  static const transposeSplit4 = 31;

  /// Splits 8-byte records into one stream per byte position.
  static const transposeSplit8 = 32;

  /// Splits floats into records of their sign and fraction and a stream of
  /// their exponents; its header is the float type: float32, bfloat16 or
  /// float16.
  static const floatDeconstruct = 33;

  /// Narrows integers to the fewest bytes their range needs, less its
  /// minimum; its header is the original width, then the minimum if any.
  static const rangePack = 35;

  /// Replaces fixed-width records with their index in an alphabet of the
  /// records present.
  static const tokenize = 36;

  /// Replaces integers with their index in an alphabet of the integers
  /// present.
  static const tokenizeNumeric = 37;

  /// Cuts bytes into segments, one stream each: the streams are variable
  /// inputs.
  static const splitN = 40;

  /// Splits records into one stream per field, from version 9: the streams
  /// are variable inputs, one per field, of records as wide as the field.
  static const splitByStruct = 41;

  /// Merges sorted runs of 32-bit integers into their sorted unique values
  /// and a bitset per value of the runs that hold it, from version 9; its
  /// header lists the sizes of the runs.
  static const mergeSorted = 43;

  /// Stores a run of one byte once; its header is the count.
  static const constant = 44;

  /// Stores a run of one fixed-width record once; its header is the count.
  static const constantFixed = 45;

  /// Cuts fixed-width records into segments, like [splitN], from version
  /// 14. With no segments, its header is the width.
  static const splitNStruct = 47;

  /// Cuts integers into segments, like [splitNStruct].
  static const splitNNumeric = 48;

  /// Codes bytes with FSE, in a stream of normalized counts and a
  /// bitstream; its header holds the number of states and of bytes.
  static const fse = 49;

  /// Codes bytes with Huffman, in a stream of weights and a bitstream; its
  /// header holds the stream count and the number of bytes.
  static const huffman = 50;

  /// Codes 16-bit records with Huffman, like [huffman].
  static const huffmanStruct = 51;

  /// Writes FSE normalized counts compactly, as Zstandard does.
  static const fseCounts = 52;

  /// Divides integers by a common divisor, from version 16; its header is
  /// the divisor.
  static const divideBy = 53;

  /// Compresses serial bytes with LZ4; its header is the original size.
  static const lz4 = 62;

  /// Splits integers into fields of bits, one stream each, from version
  /// 24: the streams are variable inputs. Its header is the width of the
  /// integers, then the bits of each field but, if the fields fill the
  /// integers, the last.
  static const bitSplit = 63;

  /// Writes each integer as the range it falls in, a byte, and its offset
  /// in that range, in a bitstream; its header holds the width and the
  /// ranges.
  static const partition = 64;

  /// Packs a literal length and a match length into a byte each, with the
  /// lengths that do not fit in a stream of integers, from version 24; its
  /// header is the split point and the match length bias. Its decoder
  /// writes two streams.
  static const muxLengths = 65;

  /// Writes integers that mostly repeat one value as the distances between
  /// the others and the others, from version 26; its header holds the
  /// repeated value.
  static const sparseNumbers = 66;

  /// Codes bytes with PIVCO Huffman, from version 27: a stream of Huffman
  /// weights and a bitstream that partitions the bytes level by level
  /// down the code tree; its header holds the number of bytes, then the
  /// block size if any.
  static const pivcoHuffman = 67;
}
