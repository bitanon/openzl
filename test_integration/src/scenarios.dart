import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:openzl/openzl.dart';

import 'harness.dart';

// Flows the way applications use openzl, end to end.
Future<void> scenarios() async {
  section('Scenarios');
  final dir = Directory.systemTemp.createTempSync('openzl_integration_');
  try {
    logArchive(dir);
    telemetry();
    image();
    await fileStreams(dir);
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// JSON log records, compressed into a file and read back.
void logArchive(Directory dir) {
  final records = [
    for (var i = 0; i < 500; i++)
      {
        'ts': 1700000000 + i,
        'level': i % 50 == 0 ? 'warn' : 'info',
        'msg': 'request ${i % 13} served',
      },
  ];
  final json = utf8.encode(records.map(jsonEncode).join('\n'));
  final file = File('${dir.path}/app.log.ozl')
    ..writeAsBytesSync(openzl.encode(json));
  final lines = utf8.decode(openzl.decode(file.readAsBytesSync())).split('\n');
  final last = jsonDecode(lines.last) as Map<String, Object?>;
  check('log archive: records', lines.length, records.length);
  check('log archive: last message', last['msg'], 'request ${499 % 13} served');
  check('log archive: smaller on disk', file.lengthSync() < json.length, true);
}

/// Sensor readings as little-endian 32-bit integers, stored as differences.
void telemetry() {
  final bytes = Uint8List(4096);
  final readings = ByteData.sublistView(bytes);
  for (var i = 0; i < 1024; i++) {
    readings.setUint32(i * 4, 20000 + i * 3 + i % 5, Endian.little);
  }
  const codec = OpenZLCodec(graph: OpenZLGraph.delta32);
  final frame = codec.encode(bytes);
  final back = ByteData.sublistView(openzl.decode(frame));
  check(
    'telemetry: last reading',
    back.getUint32(4092, Endian.little),
    readings.getUint32(4092, Endian.little),
  );
  check('telemetry: compressed', frame.length < bytes.length ~/ 2, true);
}

/// An RGB image whose channels are grouped before compression.
void image() {
  const width = 64, height = 32;
  final rgb = Uint8List(width * height * 3);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final p = (y * width + x) * 3;
      rgb[p] = x * 4;
      rgb[p + 1] = y * 8;
      rgb[p + 2] = 200;
    }
  }
  const codec = OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3);
  final frame = codec.encode(rgb);
  check('image: round trip', same(openzl.decode(frame), rgb), true);
  check('image: compressed', frame.length < rgb.length ~/ 2, true);
}

/// A file compressed and restored through the stream adapters.
Future<void> fileStreams(Directory dir) async {
  final source = File('${dir.path}/readings.txt')..writeAsStringSync(text);
  final packed = File('${dir.path}/readings.txt.ozl');
  await source.openRead().transform(openzl.encoder).pipe(packed.openWrite());
  final restored = await packed
      .openRead()
      .transform(openzl.decoder)
      .transform(utf8.decoder)
      .join();
  check('file streams: restored', restored == text, true);
  check('file streams: compressed', packed.lengthSync() < text.length, true);
}
