// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';

import 'codecs.dart';
import 'corpus.dart';
import 'openzl.dart';
import 'report.dart';

Future<void> main(List<String> args) => microbench(args, () async {
      final settings = RunSettings.current;
      final data = corpus();
      final rows = allRows();
      final small = smallRows(rows);
      // Filtered tables and machine-readable output retain microbench's format.
      // In particular, --full uses JSON to pool samples from child processes.
      final markdown =
          settings.renderer is MarkdownRenderer && settings.filter == null;
      final sink = markdown ? StringBuffer() : null;
      final encode = await measure(rows, small, data, encode: true, out: sink);
      final decode = await measure(rows, small, data, encode: false, out: sink);
      if (encode.suites.isEmpty || settings.filter != null) {
        return;
      }
      final frames = frameSizes(rows, data);
      if (markdown) {
        final smallFrames = {
          for (final MapEntry(:key, :value) in smallSizes.entries)
            key: frameSizes(small, [
              for (final input in data) input.sublist(0, value),
            ]),
        };
        settings.out!.write(report(encode, decode, frames, smallFrames));
      } else if (settings.renderer == null ||
          settings.renderer is TextRenderer) {
        settings.out!
          ..writeln('Compression ratio (1 MiB)')
          ..write(ratioTable(frames, blockSize));
      }
    });
