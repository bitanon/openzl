// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:openzl/openzl.dart';

/// Generated with meta/openzl eff3d2c8db854108e8b5b6ce178a41640740f3c9.
/// Pipe each plaintext as hex to tool/reference GRAPH VERSION FLAGS.
/// The first three columns are those arguments, in order. A null graph
/// in the last column means compare only the decompressed bytes.
final openzlVectors = [
  (0, 28, 3, '', 'dca5b1d703010115010100c294d3383dea69a700', OpenZLGraph.store),
  (
    0,
    28,
    3,
    '616263',
    'dca5b1d70301046501010361626350392f8984669c3d00',
    OpenZLGraph.auto,
  ),
  (
    1,
    28,
    3,
    '41' * 20,
    'dca5b1d7030115470201002c0100000000011441b63389f255e6236900',
    OpenZLGraph.auto,
  ),
  (
    1,
    12,
    3,
    '42' * 16,
    'cca5b1d710000000010103002c01000000011042d4926e23364d7509',
    null,
  ),
  (
    2,
    14,
    3,
    '000102030405060708090a0b0c0d0e0f' * 2,
    'cea5b1d70020000000010103001b0100000010031032547698badcfe1032547698badcfe527da6348eadb873',
    null,
  ),
  (
    2,
    28,
    0,
    '${'00010203' * 4}00',
    'dca5b1d70001120201001b0101000000050103e4e4e4e40000',
    OpenZLGraph.bitpack,
  ),
  (
    2,
    28,
    3,
    '000102030405060708090a0b0c0d0e0f' * 2,
    'dca5b1d70301212b0201001b010000000010031032547698badcfe1032547698badcfe527da6342e6beccf00',
    OpenZLGraph.bitpack,
  ),
  (
    3,
    28,
    3,
    '01020304' * 9,
    'dca5b1d7030125640201003e01000000000e244f01020304040008500401020304b3bc466a95f5221c00',
    OpenZLGraph.lz4,
  ),
  (
    4,
    8,
    3,
    '616263' * 40,
    'c8a5b1d7780000000101030016000000140128b52ffd2078550000186162630100d2d40d019abee1a7ea695d89',
    null,
  ),
  (
    4,
    28,
    3,
    '616263' * 40,
    'dca5b1d703017923020100160000000010012078550000186162630100d2d40d019abee1a7f94de8ec00',
    null,
  ),
  (
    5,
    8,
    3,
    '000000000100000002000000030000000400000005000000',
    'c8a5b1d71800000004010300dc10240101000000028102a80a54582d2d6b39ab37',
    null,
  ),
  (
    5,
    21,
    3,
    '000000000100000002000000030000000400000005000000',
    'd5a5b1d7030119e3050100dc10240501030000000002810300000000aa0254582d2d5fef258800',
    null,
  ),
  (
    5,
    28,
    3,
    '000000000100000002000000030000000400000005000000',
    'dca5b1d7030119500501009c4120010501030000000002810300000000aa0254582d2d7af8c29800',
    OpenZLGraph.delta32,
  ),
  (
    6,
    28,
    0,
    [
      for (var i = 0; i < 32; i++)
        '${i.toRadixString(16).padLeft(2, '0')}000000',
    ].join(),
    'dca5b1d70001810106010086162290000b0000030000000004041f000000000100000000',
    null,
  ),
  (
    7,
    28,
    3,
    '000102030405060708090a0b0c0d0e0f' * 32,
    'dca5b1d7030181047b02010016000000001e01600001bd000080000102030405060708090a0b0c0d0e0f0100da479d4b3123c4cfd625eb9900',
    null,
  ),
];
