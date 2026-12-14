# Integration: notes for openzl

Read with the shared `integration` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/integration/SKILL.md>,
or `../agent-skills/plugins/dart/skills/integration/SKILL.md`). These notes win
where the two disagree.

Agreement checks here: `openzl.encode(x)` == `OpenZLCodec().encode(x)` ==
`encoder.convert(x)`, a plain `List<int>` and a view at an offset give the
same frame, chunked and stream == whole, and the default `openzl` decodes
every graph's frame.

## Layout

```
main.dart            runs the sections in README order, throws on failure
src/harness.dart     inputs (text, pixels) and helpers: run / runAsync
                     (record a throw), check, checkThrows, same (bytes)
src/codec.dart       "Quickstart" and "Usage": openzl, OpenZLCodec, its
                     converters, input list types, fuse and inverted,
                     chunked and streams
src/graphs.dart      "Supported graphs": every OpenZLGraph, named in `graphs`,
                     with and without checksums, and the README RGB example
src/limits.dart      "Compatibility and limits": maxOutputSize,
                     checksum: false, the documented errors
src/scenarios.dart   end-to-end flows: a log archive on disk, sensor
                     telemetry, an RGB image, file streams
```

There is no extending section: every public class is `final`. A green run
ends with "All checks passed."; a failed one throws, listing the failed
checks.

## Where new API goes

1. **A new graph:** add it to `graphs` in `src/graphs.dart`; the section
   fails until it is there.
2. **A new option:** pass it in `src/graphs.dart` or `src/limits.dart`, and
   read it back from the codec and the converter that takes it.
3. The whole run stays well under a second.

## Traps

- `delta32` takes a multiple of four bytes and `transpose` a multiple of
  `recordWidth`: `pixels` (1200 bytes) suits both with a record width of 3.
- One conversion is one frame: two frames in one stream fail with
  `Trailing bytes`.
