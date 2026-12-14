# Preflight for openzl

Follow the matrix in `.github/workflows/test.yml`. Linux covers the SDK
floor and stable, including Node and Chrome. Windows and macOS run stable
VM tests and integration. Resolve both pubspecs before analysis. The
consumer command is `dart run main.dart` from `test_integration/`. Run the
Chrome Wasm preset as its own command.

The manual Test workflow's `release` option also checks beta, pana and
the publish dry run. It never uploads a package or creates a tag.

Both coverage scripts run VM tests, format LCOV using the local
`coverage` dev dependency and run `tool/check_coverage.dart`. No global
activation is needed. On Windows use `.\scripts\coverage.bat`.

For frame changes also run the optional [reference comparison](testing-notes.md)
when the C helper is available. Report it separately from the portable CI gates.
