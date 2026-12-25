// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

/// Does what `parallel.dart` does where there are no isolates: applies
/// [convert] to one block of [length] bytes of [src] after another, and lets
/// other events run before each. [isolates] changes nothing.
Future<List<Uint8List>> convertBlocks(
  Uint8List src,
  int length,
  int isolates,
  Uint8List Function(Uint8List block) convert,
) async {
  final copy = Uint8List.fromList(src);
  final out = <Uint8List>[];
  for (var p = 0; p == 0 || p < copy.length; p += length) {
    await Future<void>.delayed(Duration.zero);
    out.add(
      convert(Uint8List.sublistView(copy, p, min(p + length, copy.length))),
    );
  }
  return out;
}
