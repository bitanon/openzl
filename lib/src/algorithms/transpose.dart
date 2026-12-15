// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Groups the bytes of [data], records of [width] bytes, by position: the
/// first byte of every record, then the second, and so on.
///
/// The same call undoes it with the number of records as [width].
Uint8List transposeBytes(Uint8List data, int width) {
  final out = Uint8List(data.length);
  var p = 0;
  for (var column = 0; column < width; column++) {
    for (var i = column; i < data.length; i += width) {
      out[p++] = data[i];
    }
  }
  return out;
}

/// Joins [columns], the bytes at each position of the records, into
/// records as wide as the number of columns. The columns must be equally
/// long.
Uint8List joinColumns(List<Uint8List> columns) {
  final width = columns.length, count = columns[0].length;
  final out = Uint8List(count * width);
  for (var column = 0; column < width; column++) {
    final bytes = columns[column];
    if (bytes.length != count) {
      throw const FormatException('Invalid split streams');
    }
    for (var i = 0, p = column; i < count; i++, p += width) {
      out[p] = bytes[i];
    }
  }
  return out;
}

/// Joins [fields], streams of [count] values of [widths] bytes each, into
/// records of [size] bytes that hold one value of every field in turn.
Uint8List joinFields(
  List<Uint8List> fields,
  List<int> widths,
  int count,
  int size,
) {
  final out = Uint8List(count * size);
  var offset = 0;
  for (var f = 0; f < fields.length; f++) {
    final bytes = fields[f], width = widths[f];
    for (var b = 0; b < width; b++) {
      for (var i = b, p = offset + b; i < bytes.length; i += width) {
        out[p] = bytes[i];
        p += size;
      }
    }
    offset += width;
  }
  return out;
}
