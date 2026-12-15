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
1 MiB, and only standard transforms in a linear chain. Every graph in
`OpenZLGraph` writes frames the C library decodes, with or without
checksums. A C program reads them with `ZL_decompress` like any other
frame.

## From C to Dart

The decoder reads versions 8 to 28, when the frame has:

- a known content size and one serial input;
- one stored stream per block, at the end of a linear chain of at most 64
  transforms;
- only these standard transforms: constant, bit packing, delta up to 32
  bits, ZigZag, transpose, the little-endian numeric and struct
  conversions, LZ4 and Zstandard.

In C terms, frames made with `ZL_GRAPH_STORE`, `ZL_GRAPH_CONSTANT`,
`ZL_GRAPH_BITPACK`, `ZL_GRAPH_LZ4`, `ZL_GRAPH_ZSTD`, and pipelines of
`ZL_NODE_INTERPRET_AS_LE32`, `ZL_NODE_DELTA_INT` and `ZL_NODE_ZIGZAG`
ending in bit packing or a constant decode here. These are the graphs of
the reference frames in the tests.

## What does not cross

Frames that use any of these raise `FormatException: Unsupported ...` or a
similar message:

- branching graphs, where one transform feeds several streams;
- entropy-only codecs, such as Huffman and FSE without Zstandard;
- custom transforms and trained dictionaries;
- several inputs, or typed inputs, in one frame;
- frames without a stated content size.

In particular, the C library's generic graph,
`ZL_GRAPH_COMPRESS_GENERIC`, may choose any of these, so its frames do not
always decode here. Pick one of the graphs above on the C side when the
frames must be read by Dart.

## How it is checked

Expected bytes always come from the C library, never from this package's
own output:

- **Reference frames.** 27 frames written by the C library, in 14 format
  versions from 8 to 28, with and without checksums, are fixtures in the
  tests. Each decodes to its original bytes, and the encoder reproduces 7
  of them byte for byte.
- **Both directions.** `tool/check_reference.dart` drives a small C
  program, `tool/reference.c`, linked against the pinned library. It
  regenerates every fixture and has the C library decode 336 frames from
  this encoder: every graph, eight sizes from empty to just over 1 MiB, and
  six data patterns. The README's
  [interoperability check](../README.md#interoperability-check) shows how
  to build and run it.

The C program is a test tool only. openzl never links to native code.

[All guides](README.md) · Next: [Performance and platforms](performance-and-platforms.md)
