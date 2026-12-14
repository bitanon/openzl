import 'dart:convert';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';

import 'harness.dart';

// README "Compatibility and limits": the output limit, frames without
// checksums, and the documented errors.
void limitsApi() {
  section('Compatibility and limits');
  final bytes = utf8.encode(text);
  final frame = openzl.encode(bytes);

  const decoder = OpenZLDecoder(maxOutputSize: 8 << 20);
  check('decoder.maxOutputSize', decoder.maxOutputSize, 8 << 20);
  check('within the limit', same(decoder.convert(frame), bytes), true);
  final tight = OpenZLCodec(maxOutputSize: bytes.length - 1);
  check('codec.maxOutputSize', tight.maxOutputSize, bytes.length - 1);
  checkThrows<FormatException>('beyond the limit', () => tight.decode(frame));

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
  checkThrows<ArgumentError>('not a byte', () => openzl.encode([256]));
  checkThrows<ArgumentError>(
    'negative limit',
    () => const OpenZLDecoder(maxOutputSize: -1).convert(frame),
  );
}
