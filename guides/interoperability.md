# Interoperability

openzl reads and writes the frame format of Meta's
[OpenZL](https://github.com/meta/openzl) C library. This guide says which
frames cross between the two, which do not, and how that is checked.

## The pinned revision

OpenZL is young and its format still changes. This package is checked
against the C library at
[commit eff3d2c8](https://github.com/meta/openzl/tree/eff3d2c8db854108e8b5b6ce178a41640740f3c9).
Frames carry a format version, and each C release reads a range of
versions, so the version is the thing to match.

## From Dart to C

The encoder writes format version 28: one serial input, blocks of up to
1 MiB, and only standard transforms, in a chain or in a transpose split,
split by struct, n-way split, Huffman, FSE or tokenize that joins streams.
Every graph in `OpenZLGraph` writes frames the C library decodes, with or
without checksums. A C program reads them with `ZL_decompress` like any other
frame.

## From C to Dart

The decoder reads versions 8 to 28, when the frame has:

- a known content size and one serial input;
- as many transforms per block as the C library takes, 9,999 before
  version 20 and 19,999 from it, each restoring one stream, or two for
  muxed lengths: a chain over one stored stream, or graphs that join
  streams, each stored or restored by the transforms below;
- only these standard transforms: constant, bit packing, delta and ZigZag
  up to 64 bits, range packing, divide-by, sparse numbers, sentinel, float
  deconstruction, merge sorted, transpose, transpose split, split by
  struct, bit split, n-way split, the numeric and struct conversions in
  either byte order, LZ4, Zstandard, LZ with muxed lengths, Field LZ, the
  quantization of offsets and lengths, tokenization, flatpack,
  partitioning, PIVCO Huffman, and Huffman and FSE: standard transforms 15
  to 17 up to version 14, and the transforms that replaced them from
  version 15.

In C terms, frames made with `ZL_GRAPH_STORE`, `ZL_GRAPH_CONSTANT`,
`ZL_GRAPH_BITPACK`, `ZL_GRAPH_LZ4`, `ZL_GRAPH_ZSTD`, `ZL_GRAPH_LZ`,
`ZL_GRAPH_HUFFMAN`,
`ZL_GRAPH_HUFFMAN_PIVCO`, `ZL_GRAPH_FSE`, `ZL_GRAPH_FIELD_LZ`,
`ZL_GRAPH_TRANSFORMER_NUMERIC` on 16, 32 or 64-bit integers,
`ZL_GRAPH_PARTITION_BITPACK` on 16 or 32-bit integers, pipelines of
`ZL_NODE_INTERPRET_AS_LE32`, `ZL_NODE_DELTA_INT` and `ZL_NODE_ZIGZAG`
ending in bit packing or a constant, `ZL_NODE_TRANSPOSE_SPLIT`,
`ZL_NODE_QUANTIZE_OFFSETS` and `ZL_NODE_QUANTIZE_LENGTHS`,
`ZL_NODE_FLOAT32_DECONSTRUCT` and its bfloat16 and float16 twins,
`ZL_NODE_BITSPLIT_TOP8`, `ZL_NODE_BITSPLIT_FP` and `ZL_NODE_BITSPLIT_BF16`,
tokenize, split, split-by-struct and merge sorted graphs, the big-endian
conversions such as `ZL_Node_convertSerialToNumBE`, and
`ZL_NODE_FIELD_LZ` on records of 2, 4 or 8 bytes with its outputs passed
through any of these decode here. These are the graphs of the reference
frames in the tests. Inputs of 100,000 elements or more, which the
Huffman and FSE graphs code in chunks, decode too.

## What does not cross

Frames that use any of these raise `FormatException: Unsupported ...` or a
similar message:

- other standard transforms, such as dispatch, concatenation, ROLZ and
  the string transforms;
- custom transforms and trained dictionaries;
- several inputs, or typed inputs, in one frame;
- frames without a stated content size.

In particular, the C library's generic graph,
`ZL_GRAPH_COMPRESS_GENERIC`, may choose any of these, so its frames do not
always decode here. Pick one of the graphs above on the C side when the
frames must be read by Dart.

A corrupt partition stream can name a partition past the last one or run
out of offset bits. The C library's answer then depends on the processor,
or on memory it never wrote, so this decoder rejects such frames.
Likewise, an LZ match at offset 0 is invalid in the format's
specification, and the C library rejects one near the end of a block but
accepts one elsewhere, copying bytes it wrote ahead of the literals. This
decoder rejects every offset of 0.

## How it is checked

Expected bytes always come from the C library, never from this package's
own output:

- **Reference frames.** 108 frames written by the C library, in 14 format
  versions from 8 to 28, with and without checksums, are fixtures in the
  tests. Each decodes to its original bytes, and the encoder reproduces 7
  of them byte for byte.
- **Both directions.** `tool/check_reference.dart` drives a small C
  program, `tool/reference.c`, linked against the pinned library. It
  regenerates every fixture and has the C library decode 1357 frames from
  this encoder: every graph, eight sizes from empty to just over 1 MiB, 19
  data patterns, records of three widths split into a stream per byte, and
  records of five layouts split into a stream per field. It also decodes
  the C library's Huffman, FSE and PIVCO Huffman frames of 1 MiB here.
  The README's
  [interoperability check](../README.md#interoperability-check) shows how
  to build and run it.

The C program is a test tool only. openzl never links to native code.

[All guides](README.md) · Next: [Performance and platforms](performance-and-platforms.md)
