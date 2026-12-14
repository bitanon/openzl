import 'dart:typed_data';

import 'package:hashlib/codecs.dart';
import 'package:openzl/openzl.dart';
import 'package:zstd_neo/zstd_neo.dart';

void main() {
  // 1000 timestamps, one minute apart, as 32-bit integers
  final times = Uint32List.fromList([
    for (var i = 0; i < 1000; i++) 1767225600 + 60 * i,
  ]);
  final input = Uint8List.sublistView(times);

  // Compress the bytes into one OpenZL frame, then restore them
  final frame = openzl.encode(input);
  final restored = openzl.decode(frame);

  // Verify
  assert(constantTimeEquals(input, restored));
  print('${restored.length} bytes restored');

  // Compression ratio
  final percent = 100 * frame.length / input.length;
  print('${input.length} bytes => ${frame.length} bytes >>> $percent%');

  // Comparison
  final zstd = ZstdCodec().encode(input);
  print('[zstd] ${input.length} bytes => ${zstd.length} bytes');
}
