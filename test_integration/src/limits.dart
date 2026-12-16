import 'dart:convert';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';

import 'harness.dart';

// README "Compatibility and limits": the output and input limits, frames
// without checksums, and the documented errors.
Future<void> limitsApi() async {
  section('Compatibility and limits');
  final bytes = utf8.encode(text);
  final frame = openzl.encode(bytes);

  const decoder = OpenZLDecoder(maxOutputSize: 8 << 20);
  check('decoder.maxOutputSize', decoder.maxOutputSize, 8 << 20);
  check('within the limit', same(decoder.convert(frame), bytes), true);
  final tight = OpenZLCodec(maxOutputSize: bytes.length - 1);
  check('codec.maxOutputSize', tight.maxOutputSize, bytes.length - 1);
  checkThrows<FormatException>('beyond the limit', () => tight.decode(frame));

  // The input limit applies to both directions and stops a stream at the
  // chunk that passes it.
  final capped = OpenZLCodec(maxInputSize: frame.length);
  check('codec.maxInputSize', capped.maxInputSize, frame.length);
  check('encoder.maxInputSize', capped.encoder.maxInputSize, frame.length);
  check('decoder.maxInputSize', capped.decoder.maxInputSize, frame.length);
  check('frame within it', same(capped.decode(frame), bytes), true);
  checkThrows<ArgumentError>('input beyond it', () => capped.encode(bytes));
  checkThrows<FormatException>(
    'frame beyond it',
    () => OpenZLDecoder(maxInputSize: frame.length - 1).convert(frame),
  );
  final streamed = await _streamError(capped.encoder, [
    bytes.sublist(0, 7),
    bytes.sublist(7),
  ]);
  check('stream beyond it', streamed is ArgumentError, true);
  final notByte = await _streamError(openzl.encoder, [
    [1, 300],
  ]);
  check('stream of a non-byte', notByte is ArgumentError, true);

  final plain = const OpenZLCodec(checksum: false).encode(bytes);
  check('checksum: false is smaller', plain.length < frame.length, true);
  check('openzl decodes it', same(openzl.decode(plain), bytes), true);

  final corrupt = Uint8List.fromList(frame)..[frame.length ~/ 2] ^= 1;
  checkThrows<FormatException>('corrupt frame', () => openzl.decode(corrupt));
  checkThrows<FormatException>(
    'trailing bytes',
    () => openzl.decode([...frame, 0]),
  );
  checkThrows<ArgumentError>(
    'delta32 of 3 bytes',
    () => const OpenZLCodec(graph: OpenZLGraph.delta32).encode([1, 2, 3]),
  );
  checkThrows<ArgumentError>(
    'incomplete record',
    () => const OpenZLCodec(
      graph: OpenZLGraph.transpose,
      recordWidth: 3,
    ).encode([1, 2]),
  );
  checkThrows<ArgumentError>(
    'incomplete record of fields',
    () => const OpenZLCodec(
      graph: OpenZLGraph.fields,
      fields: [1, 2],
    ).encode([1, 2]),
  );
  checkThrows<ArgumentError>(
    'no fields',
    () => const OpenZLCodec(graph: OpenZLGraph.fields, fields: []).encode([1]),
  );
  checkThrows<ArgumentError>('not a byte', () => openzl.encode([256]));
  checkThrows<ArgumentError>(
    'negative limit',
    () => const OpenZLDecoder(maxOutputSize: -1).convert(frame),
  );
}

/// The error that [chunks] streamed through [converter] end with, if any.
Future<Object?> _streamError(
  Converter<List<int>, List<int>> converter,
  List<List<int>> chunks,
) =>
    Stream.fromIterable(chunks)
        .transform(converter)
        .toList()
        .then<Object?>((_) => null, onError: (Object e) => e);
