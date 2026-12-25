# Streams and files

`OpenZLCodec` is a standard `dart:convert` codec, like `utf8` or `base64`.
This guide covers its converters, how it composes with other codecs, and
how to compress files and streams.

## The codec and its converters

| Name            | What it is                                                                        |
| --------------- | --------------------------------------------------------------------------------- |
| `openzl`        | The default codec: automatic graph selection and checksums. A `const`.            |
| `OpenZLCodec`   | A codec with your options. `encode` and `decode` convert one frame.              |
| `OpenZLEncoder` | The encoding direction alone: `openzl.encoder`, or built with its own options.    |
| `OpenZLDecoder` | The decoding direction alone: `openzl.decoder`, or built with its own limits.     |

Use the converters when one side of your program only compresses or only
decompresses:

```dart
const decoder = OpenZLDecoder(maxOutputSize: 8 << 20);
final bytes = decoder.convert(frame);
```

A `Uint8List` input is read in place. Any other `List<int>` is copied
first, and each value must be a byte, from 0 to 255, or `encode` throws
`ArgumentError`. The result is always a new `Uint8List`, never a view of
your input.

## Compose with other codecs

`fuse` chains codecs. To compress text:

```dart
final text = utf8.fuse(openzl);
final frame = text.encode('sensor=7 reading=42');
print(text.decode(frame)); // sensor=7 reading=42
```

`openzl.inverted` swaps the directions, for an API that expects a codec
from frames to bytes.

## Files and streams

The encoder and decoder are stream transformers, so they work with
`File.openRead`, sockets and any other `Stream<List<int>>`:

```dart
await File('readings.txt')
    .openRead()
    .transform(openzl.encoder)
    .pipe(File('readings.txt.ozl').openWrite());

final restored = await File('readings.txt.ozl')
    .openRead()
    .transform(openzl.decoder)
    .transform(utf8.decoder)
    .join();
```

An OpenZL frame states its size in its header, before the data. So the
stream adapters collect the whole input and convert it when the stream
closes: memory grows with the input, and the output arrives as one chunk at
the end. For a file you can read whole, `readAsBytes` and `encode` do the
same with less ceremony.

For a stream from outside your program, set `maxInputSize`. The stream then
fails at the chunk that passes the limit instead of buffering on:

```dart
const codec = OpenZLCodec(maxInputSize: 64 << 20);

// An HttpRequest is a Stream<Uint8List>: cast it to the converter's type
final restored = request.cast<List<int>>().transform(codec.decoder);
```

The converters take `List<int>` chunks. A file from `openRead` already is a
`Stream<List<int>>`; a `Stream<Uint8List>` needs the `cast` first, or the
`transform` call fails at run time.

## Several frames in one file

One conversion reads exactly one frame. Two frames back to back fail with
`FormatException: Trailing bytes`. To keep several frames in one file,
such as one per column or one per day of logs, write the length of each
frame before it:

```dart
Uint8List pack(List<Uint8List> frames) {
  final out = BytesBuilder();
  for (final frame in frames) {
    out.add((ByteData(4)..setUint32(0, frame.length)).buffer.asUint8List());
    out.add(frame);
  }
  return out.takeBytes();
}

List<Uint8List> unpack(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  return [
    for (var pos = 0; pos < bytes.length; pos += 4 + view.getUint32(pos))
      openzl.decode(Uint8List.sublistView(
        bytes,
        pos + 4,
        pos + 4 + view.getUint32(pos),
      )),
  ];
}
```

In real code, check that each length fits in what is left of `bytes`
before you slice, so a damaged file throws a clear error.

## Encode in the background

`encode` runs to the end before anything else in your program does. For a
large input that can take long enough to drop frames in an app.
`encodeParallel` returns a `Future` and leaves the work to isolates:

```dart
final bytes = await File('readings.bin').readAsBytes();
final frame = await openzl.encodeParallel(bytes);
```

The frame is the one `encode` writes, byte for byte. Up to four isolates
share its 1 MiB blocks; `isolates` sets another number. Four encode an input
of 4 MiB or more about three times as fast. One block gains no speed, but
still runs in an isolate, so your program stays responsive. Starting that
isolate takes about 0.1 ms, longer than `encode` needs for a few KiB: call
`encode` for small inputs.

Each isolate needs memory of its own, and the input is copied once. A server
that already keeps every core busy gains nothing. On the web, which has no
isolates, the blocks are encoded one after another with room for other
events in between, so the page stops for one block at a time.

## Large inputs
The encoder splits its input into blocks of 1 MiB and writes them into one
frame, so there is no size to manage yourself. A frame holds at most
4,294,967,294 bytes, and the default decoder stops at 256 MiB of output:
raise `maxOutputSize` for larger frames you trust, or split large data
into several frames. [Decoding untrusted frames](untrusted-frames.md)
explains the limits.

[All guides](README.md) · Next: [Decoding untrusted frames](untrusted-frames.md)
