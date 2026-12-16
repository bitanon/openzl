# Decoding untrusted frames

A frame from a file, a network or a user can be damaged, or built on
purpose to waste memory and time. openzl decodes such frames within
limits you set and rejects what it cannot read with `FormatException`.
This guide shows the limits, what they protect, and what they do not.

## The pattern

```dart
const decoder = OpenZLDecoder(
  maxOutputSize: 8 << 20, // at most 8 MiB out
  maxInputSize: 1 << 20, // at most a 1 MiB frame in
);

Uint8List? readUpload(List<int> frame) {
  try {
    return decoder.convert(frame);
  } on FormatException catch (e) {
    log('rejected upload: ${e.message}');
    return null;
  }
}
```

`OpenZLCodec` takes the same two options for its decoder.

## Output limit

A frame states the size it decodes to, and a few bytes can state a lot:
16 MiB of zeros compress to a 364-byte frame. `maxOutputSize` caps the
decoded size, 256 MiB by default. The decoder checks the stated size
before it allocates anything, and every intermediate stream inside a block
must also fit in what is left of the limit. A frame over the limit fails
with `OpenZL output exceeds limit` before any large buffer exists.

Set the limit to the largest output your application expects, not the
largest it could survive.

## Input limit

`maxInputSize` caps the frame itself, and has no default. It matters most
for the stream adapters, which collect a whole stream before decoding: with
the limit set, the stream fails at the chunk that passes it, so an endless
upload cannot fill memory. On the encoder, the same option caps the data to
compress and throws `ArgumentError`.

## Work limit

Transforms can be chained, up to 19,999 in one block as in the C library,
and a frame can hold many blocks. Without a bound, a small frame could make the decoder rewrite the
same megabytes many times. Each transform that writes bytes is charged for
them plus 4 KiB, and a frame may spend at most eight times its output size
plus 64 KiB. Real frames stay below that: Meta's C library writes each
byte at most three times and this encoder at most six, and it keeps every
block of its own within the limit. A frame that passes the limit fails
with `OpenZL transforms exceed work limit`.

## What the errors mean

Every problem with a frame is a `FormatException`; its message says what
is wrong without echoing the data. Some you may see:

| Message                                  | Cause                                                           |
| ---------------------------------------- | --------------------------------------------------------------- |
| `Truncated OpenZL frame`                 | The frame ends too early.                                       |
| `Invalid OpenZL magic or version`        | Not an OpenZL frame, or a version outside 8 to 28.              |
| `Invalid header checksum`, `Invalid block checksum`, `Invalid content checksum` | The bytes changed after they were written.                      |
| `Trailing bytes`                         | More bytes follow the frame, such as a second frame.            |
| `OpenZL output exceeds limit`            | The frame decodes to more than `maxOutputSize`.                 |
| `OpenZL input exceeds limit`             | The frame is larger than `maxInputSize`.                        |
| `Unsupported OpenZL graph`               | The frame uses an OpenZL feature this package does not read.    |

A wrong option in your own code, such as a negative limit, is an
`ArgumentError` instead, so it is not mistaken for a bad frame.

## Checksums detect accidents, not attacks

XXH3 checksums catch a flipped bit or a cut-off download. Anyone can
compute them, so a frame changed on purpose carries valid checksums. When
it matters who wrote a frame, authenticate it, for example with an HMAC
from [hashlib](https://pub.dev/packages/hashlib), and check the tag before
you decode:

```dart
import 'package:hashlib/hashlib.dart';

final mac = sha256.hmac.by(key); // key: at least 32 random bytes

// The sender
final frame = openzl.encode(data);
final tag = mac.convert(frame).bytes;

// The receiver
if (!mac.verify(tag, frame)) {
  throw const FormatException('Forged frame');
}
final restored = openzl.decode(frame);
```

To keep the data secret too, encrypt the frame with an AEAD cipher, such
as AES-GCM or ChaCha20-Poly1305 from
[cipherlib](https://pub.dev/packages/cipherlib). Compress first, then
encrypt: encrypted bytes do not compress.

## Secrets and compression

When a secret and data an attacker controls are compressed together, the
size of the frame tells the attacker how much of their data matched the
secret. Guess by guess, they can recover it; the CRIME and BREACH attacks
on HTTPS worked this way. Compress secrets, such as tokens and passwords,
in frames of their own, or not at all.

openzl does not zero its buffers. Inputs, outputs and intermediate streams
stay in memory until the garbage collector reuses it. The
[security policy](../SECURITY.md) describes the security model and how to
report a vulnerability.

[All guides](README.md) · Next: [Interoperability](interoperability.md)
