# Security policy

## Supported versions

Security fixes are published in new releases on [pub.dev](https://pub.dev/packages/openzl). We recommend using the latest release compatible with your Dart SDK. Older major or minor lines may not receive backports; ask in a report if you need a fix on a specific version line.

## Reporting a vulnerability

**Do not** open a public issue, pull request, or discussion for undisclosed security vulnerabilities. That can put users at risk before a fix is available. Use **Report a vulnerability** (private vulnerability reporting) in the [**Security** tab](https://github.com/bitanon/openzl/security).

## What to include

Helpful information for triage and fixes:

- A short description of the issue and the affected component (frame or block parsing, a transform such as LZ4, Zstandard, bit packing, delta or transposition, graph selection in the encoder, checksum verification, or the stream adapters).
- The **affected version(s)** or commit, if known, and your environment (Dart SDK, platform: VM, JavaScript or WebAssembly) if relevant.
- **Steps to reproduce** or a minimal proof of concept when it is safe to share: the frame bytes in hex and the `OpenZLDecoder` options, or the encoder input and options.
- **Impact** (confidentiality, integrity, availability) and any suggested mitigation, if you have one.

## Our process

- We aim to **acknowledge** new reports within a few business days.
- We will work with you on **coordinated disclosure**: we prefer to fix the issue, ship a release, and only then publish an advisory, unless there is a strong reason to do otherwise.
- We may ask follow-up questions or for a re-test of a pre-release fix.

## Scope (in)

Reports we want to see include:

- A decoder that accepts a corrupt or truncated frame as valid, or returns different bytes than the reference [Meta OpenZL](https://github.com/meta/openzl) decoder for the same frame.
- Denial of service while decoding untrusted frames: memory use beyond `maxOutputSize` and the frame itself, an error other than `FormatException`, a crash, or decoding time far out of proportion to the size of the output.
- An encoder that writes a frame which this package or the reference decoder rejects or decodes to different bytes.

## Scope (out of scope or lower priority)

- Theoretical issues without a plausible impact for this package's use on supported platforms.
- Forged frames that pass checksum verification. The XXH3 checksums detect accidental corruption only; anyone can compute them. Authenticate frames from an untrusted source, for example with an HMAC or an AEAD cipher, when their integrity matters.
- Output up to `maxOutputSize` from a small frame. A compression format expands small inputs by design: a constant block of a few bytes can declare megabytes of output. Choose a limit that fits your application; the default is 256 MiB.
- Memory used by the `dart:convert` stream adapters within `maxInputSize`. They buffer the whole input until the stream closes; set `maxInputSize` for untrusted streams, and a stream fails at the chunk that passes it.
- Size side channels. Compressing a secret together with data an attacker controls lets the frame size reveal the secret, as in the CRIME and BREACH attacks. Do not mix them in one frame.
- Secrets left in memory. openzl does not zero its working memory: inputs, outputs and intermediate buffers stay in memory until the garbage collector reuses it.
- Frames that use features this package does not support. It rejects them with `FormatException`; the README lists what it reads. That is a compatibility gap, not a vulnerability.
- Valid frames whose transforms do more work than the decoder allows: each transform counts the bytes it writes plus 4 KiB, and a frame may count eight times its output size plus 64 KiB. The decoder rejects such frames by design, to keep decoding time in proportion to the output; Meta's C library decodes them.
- Vulnerabilities in your application that only misuse the public API (we may still document hardening, but the fix may be in your code).
- Automated tool output without a clear, reproducible security impact.

We appreciate responsible disclosure and will credit reporters in release notes or advisories when they wish to be named.
