import 'dart:convert';

import 'package:openzl/openzl.dart';

void main() {
  final input = utf8.encode('sensor=7 reading=42\n' * 1000);

  // Compress the bytes into one OpenZL frame, then restore them
  final frame = openzl.encode(input);
  final restored = openzl.decode(frame);

  print('${input.length} bytes compressed to ${frame.length} bytes');
  print(utf8.decode(restored).split('\n').first);
}
