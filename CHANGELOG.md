# 0.1.0

The first release: pure Dart OpenZL compression that writes version 28
frames and reads versions 8 to 28, on the VM, JavaScript and WebAssembly.

- ✨ **New**
  - `OpenZLCodec`, and `openzl`, its default instance, encode a byte list
    into one OpenZL frame and decode it again. The decoder reads frames of
    versions 8 to 28 with one serial input and a linear graph of standard
    transforms.
  - `OpenZLGraph` picks how each 1 MiB block is encoded: `auto` keeps the
    smallest of stored bytes, constants, bit packing, 8-, 16- and 32-bit
    delta pipelines and LZ4; `store`, `bitpack`, `delta32`, `transpose`,
    `lz4` and `zstd` force one.
  - XXH3 header, block and content checksums, written by default and
    verified whenever a frame has them.
  - `maxOutputSize` limits the decoded size, 256 MiB by default.
    `OpenZLEncoder` and `OpenZLDecoder` are `dart:convert` converters that
    also transform streams.
