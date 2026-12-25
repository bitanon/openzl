// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:isolate';
import 'dart:math' show max, min;
import 'dart:typed_data';

/// Applies [convert] to each block of [length] bytes of [src], the last one
/// shorter, in at most [isolates] isolates beside this one, and returns the
/// results in the order of the blocks. An empty [src] is one empty block.
///
/// Copies [src] before it returns. Each isolate takes every [isolates]-th
/// block, since blocks that lie together often take the same time.
/// `parallel_web.dart` stands in for this file on the web.
Future<List<Uint8List>> convertBlocks(
  Uint8List src,
  int length,
  int isolates,
  Uint8List Function(Uint8List block) convert,
) async {
  final count = max(1, (src.length + length - 1) ~/ length);
  final workers = min(isolates, count);
  final parts = await Future.wait([
    for (var w = 0; w < workers; w++)
      _convertPart(
        TransferableTypedData.fromList([
          for (var b = w; b < count; b += workers)
            Uint8List.sublistView(
              src,
              b * length,
              min((b + 1) * length, src.length),
            ),
        ]),
        length,
        convert,
      ),
  ]);
  return [for (var b = 0; b < count; b++) parts[b % workers][b ~/ workers]];
}

// A function of its own, so that the closure it sends to the isolate holds
// only these arguments.
Future<List<Uint8List>> _convertPart(
  TransferableTypedData part,
  int length,
  Uint8List Function(Uint8List block) convert,
) =>
    Isolate.run(() {
      final src = part.materialize().asUint8List();
      return [
        for (var p = 0; p == 0 || p < src.length; p += length)
          convert(Uint8List.sublistView(src, p, min(p + length, src.length))),
      ];
    });
