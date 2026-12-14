import 'dart:typed_data';

// Shared inputs and helpers of the integration test.
//
// This package is a plain Dart application that depends on openzl the way a
// user's project does. It proves that every public feature resolves,
// compiles and runs: each call must finish without throwing, and a decode of
// an encode must return the input. Correctness is the job of the unit tests
// in ../test, so no reference frames are checked here.

/// Log lines: the repetitive text applications compress.
final text = [
  for (var i = 0; i < 200; i++)
    'ts=${1700000000 + i} sensor=${i % 7} reading=${i * 37 % 1000} ok\n',
].join();

/// 400 RGB pixels: 1200 bytes, whole for `transpose` with a record width of
/// three and for `delta32`.
final pixels = Uint8List.fromList([
  for (var i = 0; i < 400; i++) ...[i & 255, 128, (255 - i) & 255],
]);

final failures = <String>[];
int _checks = 0;

/// Number of checks run so far.
int get checkCount => _checks;

void section(String title) {
  print('');
  print('---------- $title ----------');
}

/// Whether [a] and [b] hold the same bytes. `==` on lists is identity.
bool same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A byte list as its length, so a frame prints on one line.
String _show(Object? value) =>
    value is List<int> ? '${value.length} bytes' : '$value';

/// Runs [body], prints its result, and records a failure if it throws.
T? run<T>(String label, T Function() body) {
  _checks++;
  try {
    final value = body();
    print('$label => ${_show(value)}');
    return value;
  } catch (e, s) {
    print('$label => THREW $e\n$s');
    failures.add(label);
    return null;
  }
}

/// Async [run].
Future<T?> runAsync<T>(String label, Future<T> Function() body) async {
  _checks++;
  try {
    final value = await body();
    print('$label => ${_show(value)}');
    return value;
  } catch (e, s) {
    print('$label => THREW $e\n$s');
    failures.add(label);
    return null;
  }
}

/// Records a failure unless [actual] equals [expected].
void check(String label, Object? actual, Object? expected) {
  _checks++;
  final ok = actual == expected;
  print('$label => $actual${ok ? '' : '  [MISMATCH: expected $expected]'}');
  if (!ok) failures.add(label);
}

/// Records a failure unless [body] throws a [T].
void checkThrows<T extends Object>(String label, void Function() body) {
  _checks++;
  try {
    body();
  } on T catch (e) {
    print('$label => throws ${e.runtimeType}');
    return;
  } catch (e) {
    print('$label => threw ${e.runtimeType}  [MISMATCH: expected $T]');
    failures.add(label);
    return;
  }
  print('$label => returned  [MISMATCH: expected $T]');
  failures.add(label);
}
