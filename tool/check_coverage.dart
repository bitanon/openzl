import 'dart:io';

void main() {
  var lines = 0, hit = 0;
  var name = '';
  final files = <String>{};
  for (final line in File('coverage/lcov.info').readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      name = File(line.substring(3)).absolute.path;
      files.add(name);
    } else if (line.startsWith('DA:')) {
      final fields = line.substring(3).split(',');
      lines++;
      if (int.parse(fields[1]) > 0) {
        hit++;
      } else {
        stderr.writeln('$name:${fields.first} uncovered');
      }
    }
  }
  for (final file in Directory(
    'lib',
  ).listSync(recursive: true).whereType<File>()) {
    if (file.path.endsWith('.dart') && !files.contains(file.absolute.path)) {
      stderr.writeln('No coverage data for ${file.path}');
      exitCode = 1;
    }
  }
  print('$hit/$lines library lines covered.');
  if (hit == 0 || hit != lines) exitCode = 1;
}
