import 'dart:convert';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';

import 'harness.dart';

// README "Quickstart" and "Usage": the default codec, its converters, every
// input list type, chunked conversion and the stream adapters.
Future<void> codecApi() async {
  section('Usage');
  final bytes = utf8.encode(text);
  final encoded = run('openzl.encode', () => openzl.encode(bytes));
  if (encoded == null) return;
  check('openzl.decode', same(openzl.decode(encoded), bytes), true);
  check('compressed', encoded.length < bytes.length, true);

  const codec = OpenZLCodec();
  check('OpenZLCodec() encode', same(codec.encode(bytes), encoded), true);
  check('codec.encoder', same(codec.encoder.convert(bytes), encoded), true);
  check('codec.decoder', same(codec.decoder.convert(encoded), bytes), true);
  check('inverted', same(openzl.inverted.decode(bytes), encoded), true);
  final textCodec = utf8.fuse(openzl);
  check('utf8.fuse(openzl)', textCodec.decode(textCodec.encode(text)), text);

  // A plain List<int> and a view at an offset give the same frame.
  check('List<int> input', same(openzl.encode([...bytes]), encoded), true);
  check('List<int> frame', same(openzl.decode([...encoded]), bytes), true);
  final padded = Uint8List(bytes.length + 3)..setAll(3, bytes);
  check(
    'view at an offset',
    same(openzl.encode(Uint8List.sublistView(padded, 3)), encoded),
    true,
  );

  // The same frame from several isolates, for an input of three blocks.
  final large = Uint8List(5 << 19)..setAll(1 << 20, bytes);
  final parallel = await runAsync(
    'openzl.encodeParallel',
    () => openzl.encodeParallel(large, isolates: 3),
  );
  check(
    'parallel == whole',
    parallel != null && same(parallel, openzl.encode(large)),
    true,
  );

  // Chunked conversion collects the whole input, then writes one frame.
  final chunks = <List<int>>[];
  final sink = openzl.encoder.startChunkedConversion(
    ChunkedConversionSink<List<int>>.withCallback(chunks.addAll),
  );
  sink
    ..add(bytes.sublist(0, 7))
    ..addSlice(bytes, 7, bytes.length, true);
  check(
    'chunked == whole',
    same(chunks.expand((c) => c).toList(), encoded),
    true,
  );
  final restored = <List<int>>[];
  final decoding = openzl.decoder.startChunkedConversion(
    ChunkedConversionSink<List<int>>.withCallback(restored.addAll),
  );
  decoding
    ..add(encoded.sublist(0, 5))
    ..add(encoded.sublist(5))
    ..close();
  check(
    'chunked decode',
    same(restored.expand((c) => c).toList(), bytes),
    true,
  );

  final streamed = await runAsync(
    'stream encode, then decode',
    () =>
        Stream<List<int>>.fromIterable([bytes.sublist(0, 5), bytes.sublist(5)])
            .transform(openzl.encoder)
            .transform(openzl.decoder)
            .single,
  );
  check('stream == whole', streamed != null && same(streamed, bytes), true);
}
