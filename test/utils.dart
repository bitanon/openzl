// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'package:test/test.dart';

/// Parses a hexadecimal wire fixture.
Uint8List fromHex(String text) => Uint8List.fromList([
      for (var i = 0; i < text.length; i += 2)
        int.parse(text.substring(i, i + 2), radix: 16),
    ]);

/// Matches the exception type and full diagnostic.
Matcher throwsWith<T>(Object message) =>
    throwsA(isA<T>().having((e) => '$e', 'toString()', message));
