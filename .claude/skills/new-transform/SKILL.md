---
name: "new-transform"
description: "Add or extend an OpenZL transform, decoding path or compression graph in this Dart library. Use when implementing a standard transform ID, a graph option or new frame compatibility."
---

# Add an OpenZL transform

1. Establish the wire contract against the Meta revision in the README.
   Read `src/openzl/common/wire_format.h`, the registration in
   `src/openzl/codecs/decoder_registry.c` and the codec's bindings and spec.
   Record the allowed versions, stream types, element widths, private header,
   output length and empty-input behavior. A standard transform ID and the
   selector number in `tool/reference.c` belong to different namespaces.
2. Check the graph shape. The reader routes streams as the C library
   does: each node reads the streams after the previous node's, in
   reverse order, and writes one later stream; stored streams fill the
   rest. `inputCount` in `decoding/nodes.dart` gives each ID's fixed
   inputs, or 0 when the block gives the number as variable inputs (the
   transpose and n-way splits). A transform that reads several streams gets
   its case in `restoreJoin` (`decoding/join.dart`). Only muxed lengths
   writes two streams: `readPayload` reads the second distance into
   `Node.second` and `restoreMux` returns both outputs; another
   multi-output transform needs the same. The C library hands a transform
   its inputs in reverse order of the streams: decode a C frame by hand to
   confirm which stream is which.
   The writer lays out any tree of `Plan`s up to the encoder's 64 nodes a
   block (`_maxNodes` in `select.dart`), or 1,024 for a block split into
   fields (`_mostNodes` in `fields.dart`); the decoder takes the C library's
   limit, 19,999 from version 20. Check the longest composed graph, including a split whose
   columns each run auto.
3. Add the ID to `TransformId` in `lib/src/core/format.dart`, and the
   algorithm, both directions, in a file of `lib/src/algorithms/`. In
   `lib/src/decoding/`, add a `restore` function to `transforms.dart` that
   checks the version and header, then calls the algorithm; give the ID its
   input kind, and a case that calls the function, in `restore.dart`. Check
   the computed output against the `limit` the block passes, the remaining
   output plus 64 KiB, before allocating. Charge a decoding table whose
   size the frame chooses, as the 16-bit Huffman table, to the budget.
   Track the new type and width, including conversions that return the
   input view. Leave checksum verification at the frame and block
   boundaries. A transform that writes a new buffer is
   charged the bytes it writes plus 4 KiB against the frame's work limit,
   eight times the output plus 64 KiB: the C library's graphs write each
   byte at most three times and this encoder's six. `Plan.work` bounds what
   a plan charges, and a split is dropped when its block would pass the
   limit; a new conversion belongs in its `_relabels`, and a new join, or
   a table the frame sizes, needs its own case there. A transform
   with a higher fixed cost than a Zstandard call needs those constants
   revisited. Return an output that owns its buffer,
   or one at most twice its size: blocks keep their outputs until the end.
4. For encoding, build a `Plan` (`lib/src/encoding/`) in **decoder order**.
   A transform applied first during encoding goes last in the plan; one
   that reads several streams is the `join` of a `Plan.join`, with the
   plans of its inputs in the order its decoder takes them. In
   automatic mode (`_autoPlan` in `select.dart`; integer candidates in
   `numeric.dart`) compare the whole plan size including headers against
   the stored candidate. Account
   for record boundaries when splitting blocks. For a user-selectable graph,
   update `OpenZLGraph` and its case in `choosePlan`, the README graph table
   and the `graphs` map in `test_integration/src/graphs.dart` (the
   `integration` skill).
5. Follow the [testing notes](../../testing-notes.md). Add reference frames,
   malformed headers, size-limit cases and multiblock coverage. Verify that
   Meta decodes new Dart output. If the graph imposes input alignment, adapt
   the graph loops in the tests, the integration app's inputs
   (`test_integration/src/harness.dart`) and `tool/check_reference.dart`.
   For hot paths, measure representative inputs with the benchmark skill.
