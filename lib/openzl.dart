// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// OpenZL compression for a single serial input.
///
/// See [OpenZLGraph] for encoding strategies and [OpenZLDecoder] for limits.
library;

import 'src/decoder.dart' show OpenZLDecoder;
import 'src/graph.dart' show OpenZLGraph;

export 'src/codec.dart' show OpenZLCodec, openzl;
export 'src/decoder.dart' show OpenZLDecoder;
export 'src/encoder.dart' show OpenZLEncoder;
export 'src/graph.dart' show OpenZLGraph;
