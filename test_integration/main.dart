import 'src/codec.dart';
import 'src/graphs.dart';
import 'src/harness.dart';
import 'src/limits.dart';
import 'src/scenarios.dart';

// Integration test: a plain Dart application that depends on openzl like a
// user's project does, and runs every public feature of
// package:openzl/openzl.dart. It proves the package resolves, compiles and
// works; it does not prove the frames correct (the unit tests in ../test do).
// The run throws at the end if any call threw or a round trip did not return
// its input.
//
//   dart pub get && dart run main.dart

Future<void> main() async {
  final watch = Stopwatch()..start();

  // features, in README order
  await codecApi();
  graphsApi();
  await limitsApi();

  // how applications use them
  await scenarios();

  print('');
  print('$checkCount checks in ${watch.elapsedMilliseconds} ms');
  if (failures.isNotEmpty) {
    throw StateError('${failures.length} checks failed: $failures');
  }
  print('All checks passed.');
}
