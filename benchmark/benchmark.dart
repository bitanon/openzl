// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';

import 'openzl.dart';
import 'ratios.dart';
import 'report.dart';

Future<void> main(List<String> args) => microbench(args, () async {
      final settings = RunSettings.current;
      final inputs = corpus();
      // Filtered tables and machine-readable output retain microbench's format.
      // In particular, --full uses JSON to pool samples from child processes.
      final markdown =
          settings.renderer is MarkdownRenderer && settings.filter == null;
      final sink = markdown ? StringBuffer() : null;
      final encode = await measure(algorithms, inputs, encode: true, out: sink);
      final decode =
          await measure(algorithms, inputs, encode: false, out: sink);
      if (encode.suites.isEmpty || settings.filter != null) {
        return;
      }
      final data = inputs.values.last;
      if (markdown) {
        settings.out!.write(report(encode, decode, frameSizes(data)));
      } else if (settings.renderer == null ||
          settings.renderer is TextRenderer) {
        settings.out!
          ..writeln('Compression ratio and encoded bytes (1 MiB)')
          ..write(ratioTable(frameSizes(data), data.first.length));
      }
    });
