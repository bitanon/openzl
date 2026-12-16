// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' as archive;
import 'package:brotli_fast/brotli_fast.dart' as brotli;
import 'package:dart_lz4/dart_lz4.dart' as lz4;
import 'package:es_compression/brotli.dart' as es_brotli;
import 'package:es_compression/lz4.dart' as es_lz4;
import 'package:es_compression/zstd.dart' as es_zstd;

import 'corpus.dart';
import 'openzl.dart';

/// Other pure-Dart codecs. Zstandard writes no checksum; the rest use their
/// package's defaults.
final Rows pure = {
  'Zstandard 1': (_) => const archive.ZstdCodec(level: 1, frameChecksum: false),
  zstandard: (_) => const archive.ZstdCodec(frameChecksum: false),
  'Zstandard 19': (_) =>
      const archive.ZstdCodec(level: 19, frameChecksum: false),
  'Brotli 5': (_) => const brotli.BrotliCodec(),
  'LZ4': (_) => const lz4.Lz4Codec(),
  'zlib': (_) => const _PureZLib(),
  'bzip2': (_) => const archive.BZip2Codec(),
  'xz': (_) => const archive.XzCodec(),
};

/// The C libraries through FFI, keeping those that load on this machine.
Rows nativeRows() {
  _locateLibraries();
  final rows = <String, CodecFor>{
    'Zstandard 3$native': (_) => es_zstd.ZstdCodec(level: 3),
    'Brotli 5$native': (_) => es_brotli.BrotliCodec(level: 5),
    'LZ4$native': (_) => es_lz4.Lz4Codec(),
    'zlib$native': (_) => zlib,
  };
  rows.removeWhere((name, codec) {
    try {
      checkedFrame(name, codec(inputs.first), inputs.first.build(1024));
      return false;
    } catch (error) {
      stderr.writeln('Leaving out $name: $error');
      return true;
    }
  });
  return rows;
}

/// Every row of the main tables: OpenZL, other pure-Dart codecs, then C.
Rows allRows() => {...openzl, ...pure, ...nativeRows()};

/// The rows of the small-input tables, out of [rows].
Rows smallRows(Rows rows) => {
      for (final name in [auto, zstandard, '$zstandard$native'])
        if (rows.containsKey(name)) name: rows[name]!,
    };

/// es_compression looks for its libraries beside the program and in its
/// package, whose location a compiled program no longer knows. Point it at
/// the package's copies, found through the package config of the working
/// directory.
void _locateLibraries() {
  final (os, extension) = Platform.isWindows
      ? ('win', 'dll')
      : Platform.isMacOS
          ? ('mac', 'dylib')
          : ('linux', 'so');
  final config = File('.dart_tool/package_config.json').absolute;
  if (!config.existsSync()) {
    return;
  }
  final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  final packages =
      (json['packages']! as List<Object?>).cast<Map<String, Object?>>();
  final package = packages.where((p) => p['name'] == 'es_compression');
  if (package.isEmpty) {
    return;
  }
  var root = package.first['rootUri']! as String;
  root = root.endsWith('/') ? root : '$root/';
  String? library(String module) {
    final path = config.uri
        .resolve(root)
        .resolve('lib/src/$module/blobs/es$module-${os}64.$extension')
        .toFilePath();
    return File(path).existsSync() ? path : null;
  }

  // Each setter throws once its library is loaded, so set each only once.
  es_zstd.ZstdCodec.libraryPath ??= library('zstd');
  es_brotli.BrotliCodec.libraryPath ??= library('brotli');
  es_lz4.Lz4Codec.libraryPath ??= library('lz4');
}

/// zlib in pure Dart. `archive`'s own zlib codecs call `dart:io` on the VM,
/// so this one calls the encoder and decoder that the web uses.
final class _PureZLib extends Codec<List<int>, List<int>> {
  const _PureZLib();

  @override
  Converter<List<int>, List<int>> get encoder => const _ZLibConverter(true);

  @override
  Converter<List<int>, List<int>> get decoder => const _ZLibConverter(false);
}

final class _ZLibConverter extends Converter<List<int>, List<int>> {
  const _ZLibConverter(this.encode);

  final bool encode;

  @override
  List<int> convert(List<int> input) => encode
      ? const archive.ZLibEncoderWeb().encodeBytes(input)
      : const archive.ZLibDecoderWeb().decodeBytes(input);
}
