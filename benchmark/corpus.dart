// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math';
import 'dart:typed_data';

/// One benchmark input: how to build it and how its records are laid out.
final class Input {
  /// Describes an input that [_fill] writes from a seeded generator.
  const Input(this.name, this.width, this.fields, this.about, this._fill);

  /// The column name in every table.
  final String name;

  /// Bytes per record, for the `transpose` graph.
  final int width;

  /// Bytes per field of each record, for the `fields` graph.
  final List<int> fields;

  /// What the input holds, for the report's notes.
  final String about;

  final void Function(ByteData data, Random random) _fill;

  /// The input at [size] bytes, the same on every run.
  Uint8List build(int size) {
    final data = ByteData(size);
    _fill(data, Random(421));
    return Uint8List.sublistView(data);
  }
}

/// Every input in column order: numbers and records first, then text and
/// noise. Each size is a whole number of records.
const inputs = [
  Input(
    'Timestamps',
    8,
    [8],
    '64-bit microsecond times about a second apart',
    _timestamps,
  ),
  Input('Counters', 4, [4], 'consecutive 32-bit integers', _counters),
  Input('Codes', 4, [4], '300 distinct 32-bit codes in random order', _codes),
  Input(
    'Readings',
    4,
    [4],
    'a float32 sensor walk in steps of 0.01',
    _readings,
  ),
  Input(
    'Records',
    16,
    [4, 4, 2, 2, 4],
    '16-byte rows of an ID, a time, a kind, flags and a float32 value',
    _records,
  ),
  Input('Weights', 4, [4], 'normally distributed float32 weights', _weights),
  Input('Logs', 1, [1], 'web server access log lines', _logs),
  Input('Random', 1, [1], 'random bytes', _random),
];

/// The size of the main tables: one OpenZL block.
const blockSize = 1 << 20;

/// The small sizes: the start of each input.
const smallSizes = {'1 KiB': 1024, '32 B': 32};

/// Every input at [blockSize], in [inputs] order.
List<Uint8List> corpus() =>
    [for (final input in inputs) input.build(blockSize)];

void _timestamps(ByteData data, Random random) {
  var t = 1781000000000000;
  for (var i = 0; i < data.lengthInBytes; i += 8) {
    t += 1000000 + random.nextInt(50000);
    data.setInt64(i, t, Endian.little);
  }
}

void _counters(ByteData data, Random random) {
  for (var i = 0; i < data.lengthInBytes; i += 4) {
    data.setUint32(i, i ~/ 4, Endian.little);
  }
}

void _codes(ByteData data, Random random) {
  for (var i = 0; i < data.lengthInBytes; i += 4) {
    data.setUint32(i, random.nextInt(300) * 1000003, Endian.little);
  }
}

void _readings(ByteData data, Random random) {
  var x = 20.0;
  for (var i = 0; i < data.lengthInBytes; i += 4) {
    x += (random.nextDouble() - 0.5) * 0.1;
    data.setFloat32(i, (x * 100).round() / 100, Endian.little);
  }
}

void _records(ByteData data, Random random) {
  const kinds = [1, 1, 1, 2, 2, 3, 7];
  var id = 100000;
  var time = 1781000000;
  for (var i = 0; i < data.lengthInBytes; i += 16) {
    id += 1;
    time += random.nextInt(3);
    data
      ..setUint32(i, id, Endian.little)
      ..setUint32(i + 4, time, Endian.little)
      ..setUint16(i + 8, kinds[random.nextInt(kinds.length)], Endian.little)
      ..setUint16(i + 10, random.nextInt(10) == 0 ? 0x8001 : 1, Endian.little)
      ..setFloat32(i + 12, 50 + random.nextDouble() * 10, Endian.little);
  }
}

void _weights(ByteData data, Random random) {
  for (var i = 0; i < data.lengthInBytes; i += 4) {
    final normal = sqrt(-2 * log(1 - random.nextDouble())) *
        cos(2 * pi * random.nextDouble());
    data.setFloat32(i, normal * 0.02, Endian.little);
  }
}

void _logs(ByteData data, Random random) {
  const methods = ['GET', 'GET', 'GET', 'GET', 'GET', 'POST', 'PUT', 'DELETE'];
  const paths = [
    '/api/items/',
    '/api/users/',
    '/api/orders/',
    '/static/app.js',
    '/static/app.css',
    '/health',
    '/login',
    '/search?q=',
  ];
  const statuses = [200, 200, 200, 200, 200, 200, 200, 304, 404, 500];
  final hosts = [
    for (var i = 0; i < 40; i++)
      '10.0.${random.nextInt(8)}.${2 + random.nextInt(250)}',
  ];
  var time = DateTime.utc(2026, 12, 14, 15).millisecondsSinceEpoch;
  var at = 0;
  while (at < data.lengthInBytes) {
    time += random.nextInt(400);
    final path = paths[random.nextInt(paths.length)];
    final status = statuses[random.nextInt(statuses.length)];
    final line = [
      DateTime.fromMillisecondsSinceEpoch(time, isUtc: true).toIso8601String(),
      hosts[random.nextInt(hosts.length)],
      methods[random.nextInt(methods.length)],
      path.endsWith('/') || path.endsWith('=')
          ? '$path${random.nextInt(100000)}'
          : path,
      status,
      status == 304 ? 0 : 200 + random.nextInt(20000),
      '${1 + random.nextInt(120)}ms\n',
    ].join(' ');
    for (final unit in line.codeUnits) {
      if (at < data.lengthInBytes) {
        data.setUint8(at++, unit);
      }
    }
  }
}

void _random(ByteData data, Random random) {
  for (var i = 0; i < data.lengthInBytes; i++) {
    data.setUint8(i, random.nextInt(256));
  }
}
