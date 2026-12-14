# _next_

Bounded decoding work and stream input, smaller frames for repeated
words, and faster encoding on the Dart VM.

- 💥 **Breaking Changes**
  - The decoder bounds the work of a frame's transforms: each counts the
    bytes it writes plus 4 KiB, up to eight times the output size plus
    64 KiB. Frames that need more, in any version from 8 to 28, are now
    rejected with `FormatException`: a 471-byte frame of 61 delta passes
    over a 64 MiB constant took 8.6 seconds to decode, and a 1 MiB frame of
    one-byte Zstandard blocks 24 seconds. Meta's C library decodes such
    frames, but neither it nor this encoder writes them.
- ✨ **New**
  - `maxInputSize` on `OpenZLCodec`, `OpenZLEncoder` and `OpenZLDecoder`
    limits the input of a conversion. Larger input throws, and a stream
    fails at the chunk that passes the limit instead of buffering on.
- 🔧 **Improvements**
  - A repeated 16- or 32-bit word compresses to a constant stride: 1 MiB of
    one repeated word now takes 48 bytes instead of 4,158.
- ⚡ **Performance**
  - On the x64 Dart VM (AOT), the default encoder was about 4.7× faster
    on 1 MiB of consecutive 32-bit counters. For 1 MiB of random bytes,
    `OpenZLGraph.bitpack` encoded about 13× faster and decoded about 7×
    faster. The encoded bytes are unchanged.
- 🐛 **Fixes**
  - A small Zstandard block no longer keeps the decoder's 128 KiB of slack
    after its output, which a frame of many such blocks multiplied.
  - Chunked conversions and stream adapters reject values outside 0 to 255
    with `ArgumentError`, as `convert` does. They kept only the low byte:
    `[300, 1]` was encoded as `[44, 1]`.
- 📝 **Documentation**
  - The Quickstart compresses timestamps, 4,000 bytes to 46, which
    Zstandard alone cannot compress. The README says that text compresses
    best with `OpenZLGraph.zstd`.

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
