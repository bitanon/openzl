import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:openzl/openzl.dart';

void main() {
  print('Numbers and records: openzl against standalone Zstandard');

  // 10,000 timestamps, one minute apart, as 32-bit integers
  final times = Uint32List.fromList([
    for (var i = 0; i < 10000; i++) 1767225600 + 60 * i,
  ]);
  compare('timestamps', Uint8List.sublistView(times));

  // 20,000 temperatures in hundredths of a degree, as 16-bit integers,
  // each within 0.03 degrees of the one before
  var temperature = 2150;
  final temperatures = Int16List.fromList([
    for (var i = 0; i < 20000; i++) temperature += _random() % 7 - 3,
  ]);
  compare('temperatures', Uint8List.sublistView(temperatures));

  // 5,000 sensor records of 8 bytes: time, temperature and humidity
  final records = ByteData(8 * 5000);
  var humidity = 4000;
  for (var i = 0; i < 5000; i++) {
    records.setUint32(i * 8, 1767225600 + 10 * i, Endian.little);
    records.setInt16(
        i * 8 + 4, temperature += _random() % 5 - 2, Endian.little);
    records.setUint16(i * 8 + 6, humidity += _random() % 3 - 1, Endian.little);
  }
  compare(
    'sensor records',
    records.buffer.asUint8List(),
    const OpenZLCodec(graph: OpenZLGraph.fields, fields: [4, 2, 2]),
  );

  // A 128 x 128 RGB gradient, three bytes per pixel
  final pixels = Uint8List.fromList([
    for (var y = 0; y < 128; y++)
      for (var x = 0; x < 128; x++) ...[x * 2, y * 2, 160],
  ]);
  compare(
    'RGB pixels',
    pixels,
    const OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3),
  );
  print('');

  print('Text: the zstd graph matches Zstandard');
  final log = utf8.encode([
    for (var i = 0; i < 2000; i++)
      'GET /api/items/${i % 50} 200 ${12 + i % 7}ms\n',
  ].join());
  compare('access log', log, const OpenZLCodec(graph: OpenZLGraph.zstd));
  print('');

  print('Frames from outside');
  final frame = openzl.encode(Uint8List.sublistView(times));
  final flipped = Uint8List.fromList(frame)..[frame.length - 10] ^= 1;
  reject('a flipped bit', () => openzl.decode(flipped));
  final zeros = openzl.encode(Uint8List(16 << 20));
  print('  ${'16 MiB of zeros'.padRight(16)}${_size(zeros.length)} frame');
  const decoder = OpenZLDecoder(maxOutputSize: 1 << 20);
  reject('a 1 MiB limit', () => decoder.convert(zeros));
}

/// Prints the size of [input], of its frame from [codec], and of
/// standalone Zstandard's frame, after checking the round trip.
void compare(String name, List<int> input, [OpenZLCodec codec = openzl]) {
  final frame = codec.encode(input);
  final restored = codec.decode(frame);
  var same = restored.length == input.length;
  for (var i = 0; same && i < input.length; i++) {
    same = restored[i] == input[i];
  }
  if (!same) {
    throw StateError('$name did not round trip');
  }
  final zstd = ZstdCodec().encode(input);
  print('  ${name.padRight(16)}${_size(input.length)} => '
      '${_size(frame.length)} ${codec.graph.name.padRight(10)}'
      'zstd ${_size(zstd.length)}');
}

/// Prints the message of the [FormatException] that [decode] throws.
void reject(String name, void Function() decode) {
  try {
    decode();
  } on FormatException catch (e) {
    print('  ${name.padRight(16)}rejected: ${e.message}');
    return;
  }
  throw StateError('$name was accepted');
}

/// [bytes] with thousands separators, right-aligned.
String _size(int bytes) {
  final digits = '$bytes';
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  return '${grouped.padLeft(6)} B';
}

// A fixed pseudorandom sequence, so every run prints the same sizes. The
// products stay below 2^53, exact on the web too.
var _seed = 421;
int _random() => (_seed = (_seed * 214013 + 2531011) & 0x7fffffff) >> 16;
