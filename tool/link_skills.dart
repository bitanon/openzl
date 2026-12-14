// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

const _shared = [
  'benchmark',
  'bug-fix',
  'commit-and-changelog',
  'integration',
  'optimize',
  'preflight',
  'release',
  'security-audit',
  'testing',
];

void main(List<String> args) {
  if (args.length > 1 ||
      !File('.claude/skills/new-transform/SKILL.md').existsSync()) {
    throw ArgumentError(
      'Run dart run tool/link_skills.dart [agent-skills checkout] from the openzl root.',
    );
  }
  final checkout = args.isEmpty ? '../agent-skills' : args.single;
  final sources = {
    for (final name in _shared) name: '$checkout/plugins/dart/skills/$name',
    'new-transform': '.claude/skills/new-transform',
  };

  // Check every target and existing entry before creating any links.
  final pending = <Link, String>{};
  for (final entry in sources.entries) {
    final source = Directory(entry.value);
    if (!File('${source.path}/SKILL.md').existsSync()) {
      throw StateError(
        'Missing ${source.path}/SKILL.md. Check the agent-skills checkout.',
      );
    }
    final target = source.resolveSymbolicLinksSync();
    final link = Link('.agents/skills/${entry.key}');
    final type = FileSystemEntity.typeSync(link.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      pending[link] = target;
    } else if (type != FileSystemEntityType.link ||
        !Directory(link.path).existsSync() ||
        Directory(link.path).resolveSymbolicLinksSync() != target) {
      throw StateError(
        'Refusing to replace ${link.path}. Inspect its target first.',
      );
    }
  }

  for (final entry in pending.entries) {
    entry.key.createSync(entry.value, recursive: true);
  }
  for (final name in sources.keys) {
    if (!File('.agents/skills/$name/SKILL.md').existsSync()) {
      throw StateError('Cannot read the linked $name skill.');
    }
  }
  print('${sources.length} skills ready (${pending.length} links created).');
}
