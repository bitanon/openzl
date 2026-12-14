@echo off
call dart test -p vm --coverage=coverage/data || exit /b 1
call dart run coverage:format_coverage --lcov --in=coverage/data --out=coverage/lcov.info --report-on=lib --packages=.dart_tool/package_config.json || exit /b 1
call dart run tool/check_coverage.dart || exit /b 1
