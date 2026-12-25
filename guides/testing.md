# Testing

This guide explains how openzl is tested: where each test lives, where the
expected values come from, and how to check both directions against Meta's
C library.

## The principle

Every expected frame comes from Meta's C library, never from this
package's own output. An encoder and a decoder written together can share
a mistake, and a round trip between them would never notice. A frame
written by the C library, decoded here, catches it.

## Layout

```text
test/
  openzl_test.dart        known answers from the C library, round trips,
                          checksums, ownership, stream adapters, boundaries
  decoder_test.dart       rejection, truncation and single-bit mutation
  benchmark_test.dart     VM only: the benchmark corpus, ratio table, report
                          and README sync tool
  compare/
    bitpack_test.dart     bit packing against the OpenZL spec
  fixtures/
    openzl_vectors.dart   frames written by Meta OpenZL at the pinned revision
  utils.dart              fromHex and the throwsWith matcher
test_integration/         a consumer app that calls every public API element
```

## Known answers

`test/fixtures/openzl_vectors.dart` holds 108 frames written by the C
library, in 14 format versions from 8 to 28, with and without checksums.
Each row records the C graph selector, the format version, the checksum
flags, the plaintext and the frame, all as the C helper received and
produced them:

```dart
(0, 28, 3, '616263', 'dca5b1d70301046501010361626350392f8984669c3d00',
    OpenZLGraph.auto),
```

That is selector 0 (store), version 28, flags 3 (both checksums), the
plaintext `abc` and the 23-byte frame. Every row must decode to its
plaintext. When the last column names a graph, the Dart encoder must also
write the same frame, byte for byte; 7 rows do. A null graph means the C
library made a choice this encoder does not, so only the decoded bytes are
compared.

Never edit a frame by hand. Regenerate it with the C helper at the pinned
revision.

## Round trips

Round trips cannot prove interoperability, but they find bugs at the edges
of the encoder: every graph over lengths around block and record
boundaries, inputs at a byte offset inside a larger buffer, plain lists
instead of `Uint8List`, bit widths around byte boundaries, varints around
127 and 128, and streams split at every byte.

## Rejection

`decoder_test.dart` feeds the decoder frames that must fail, and matches
each `FormatException` message in full with `throwsWith`:

- a table of malformed frames, one per check in the decoder;
- every truncation and every single-bit flip of the checksummed C frames;
- sizes that would allocate past the output limit, which must fail before
  the allocation;
- transform chains that do more work than the budget allows.

With checksums on, a mutation stops at the first checksum. Test malformed
frames with checksums off as well, to reach each transform's own checks.

## Every platform

```sh
dart test -p vm      # while you work
dart test            # the VM and Node.js
dart test -P wasm    # WebAssembly on Chrome
```

Unit tests never run the C helper, so they work on Node.js and Chrome. CI
runs them on Linux, macOS and Windows, with Dart 3.0.0 and the latest
stable. Code with a separate dart2js path, such as `hash32`, takes an
argument that selects the path, so the VM tests cover both.

## Coverage

```sh
sh scripts/coverage.sh          # scripts\coverage.bat on Windows
dart run tool/check_coverage.dart
```

Every line of `lib/` must run. Line coverage counts `if (x) y();` as run
when only the condition ran, so the code braces every branch body on its
own line. When a line is not covered, find the input that reaches it and
make it a test, preferably with a frame the C library accepts.

## The integration app

`test_integration/` is a separate app that uses openzl as a dependency, the
way an application does. It has one file per README area (codec, graphs,
limits, scenarios), checks that the calls work and agree, and throws at
the end on any failure.

```sh
cd test_integration && dart pub get && dart run main.dart
dart run tool/check_integration_api.dart
```

The second command checks that the app uses every public API element. A
new public name needs a call there.

## Against the C library

`tool/reference.c` is a small C program linked against Meta OpenZL at the
pinned revision. It reads hex on standard input and writes hex: given a
graph selector, a format version and checksum flags, it compresses, and
given a selector of `-1`, it decodes. The README's
[interoperability check](../README.md#interoperability-check) shows how to
build it.

```sh
dart run tool/check_reference.dart build/reference
```

The check regenerates every fixture and compares it with the stored one,
then has the C library decode 1357 frames from this encoder: every graph,
at eight sizes from empty to just over 1 MiB, with 19 data patterns,
records of three widths split into a stream per byte, and records of five
layouts split into a stream per field. Last, the C library compresses 1 MiB
with its Huffman, FSE and PIVCO Huffman graphs, more than 64 transforms a
block, and this decoder reads them back. It prints
`Verified 108 C fixtures, 3 C frames of 1 MiB and 1357 Dart frames.`

Run it whenever a change touches how frames are read or written. It is not
part of CI, because it needs the C library built.

[All guides](README.md) · Next: [Benchmarking](benchmarking.md)
