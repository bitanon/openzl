# Consumer app

`test_integration/` is a standalone path consumer. From that directory run
`dart pub get` and `dart run main.dart`. Only import the public library
`package:openzl/openzl.dart`.

The graph loop in `main.dart` covers both checksum settings, explicit
converters and stream conversion. Exercise new constructors, members and
options there. Keep inputs aligned to each selected graph and test the
default decoder on frames written with custom encoder options. There is
currently no generated API coverage checker.
