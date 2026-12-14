// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:typed_data';

/// The base of the encoder and the decoder: a converter of byte lists whose
/// chunked conversions collect the input and convert it on close.
abstract base class ByteConverter extends Converter<List<int>, List<int>> {
  /// A converter whose chunked conversions pass the input length so far and
  /// [maxInputSize] to [_checkInput], which throws when it is too long.
  const ByteConverter(this._checkInput);

  final void Function(int length, int? limit) _checkInput;

  /// Maximum input size in bytes, or null for no limit.
  int? get maxInputSize;

  @override
  ByteConversionSink startChunkedConversion(Sink<List<int>> sink) =>
      _InputSink(sink, this);
}

/// Returns [input] as bytes: a [Uint8List] as it is, any other list as a
/// copy, after checking that each value is a byte.
Uint8List toBytes(List<int> input) {
  if (input is Uint8List) {
    return input;
  }
  _checkBytes(input, 0, input.length, 0);
  return Uint8List.fromList(input);
}

// Throws if a value of [values] from [start] to [end] is not a byte. The
// error names its index in the whole input: [offset] more than in [values].
void _checkBytes(List<int> values, int start, int end, int offset) {
  for (var i = start; i < end; i++) {
    final value = values[i];
    if (value < 0 || value > 255) {
      throw ArgumentError.value(
        value,
        'input[${offset + i}]',
        'Expected a byte',
      );
    }
  }
}

// Collects a chunked conversion's input and converts it on close. Each
// chunk is checked as it arrives: its values must be bytes, and the total
// must fit the converter's input limit. After a failed chunk the sink drops
// its input and closes without output.
final class _InputSink extends ByteConversionSink {
  _InputSink(this._sink, this._converter);

  final Sink<List<int>> _sink;
  final ByteConverter _converter;
  BytesBuilder? _input = BytesBuilder();
  var _length = 0;
  var _closed = false;

  @override
  void add(List<int> chunk) => addSlice(chunk, 0, chunk.length, false);

  @override
  void addSlice(List<int> chunk, int start, int end, bool isLast) {
    RangeError.checkValidRange(start, end, chunk.length);
    try {
      final input = _input;
      if (input == null) {
        return;
      }
      _input = null;
      _converter._checkInput(_length + end - start, _converter.maxInputSize);
      if (chunk is! Uint8List) {
        _checkBytes(chunk, start, end, _length - start);
      }
      input.add(
        start == 0 && end == chunk.length ? chunk : chunk.sublist(start, end),
      );
      _length += end - start;
      _input = input;
    } finally {
      if (isLast) {
        close();
      }
    }
  }

  @override
  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    final input = _input;
    _input = null;
    if (input != null) {
      _sink.add(_converter.convert(input.takeBytes()));
    }
    _sink.close();
  }
}
