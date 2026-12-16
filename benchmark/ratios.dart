// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'codecs.dart';
import 'corpus.dart';
import 'openzl.dart';
import 'report.dart';

/// Print the compression ratio of every codec on one block of each input.
void main() {
  print(ratioTable(frameSizes(allRows(), corpus()), blockSize));
}
