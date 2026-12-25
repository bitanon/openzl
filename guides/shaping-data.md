# Shaping data for compression

openzl finds structure in fixed-width integers. How you lay out your data
before you call `encode` often matters more than the graph you choose. The
sizes below come from 10,000 temperatures in hundredths of a degree, each
within 0.03 degrees of the one before, and from 5,000 sensor records of a
32-bit time, a 16-bit temperature and a 16-bit humidity.

## Store numbers as binary integers

The same 10,000 temperatures, written three ways:

| Layout                              |   Bytes | openzl `auto` | openzl `zstd` |
| ----------------------------------- | ------: | ------------: | ------------: |
| Text, one number per line           |  49,999 |         5,985 |         9,427 |
| 16-bit integers                     |  20,000 |         3,789 |               |
| 32-bit integers                     |  40,000 |         3,791 |               |

As text, the numbers are only digits to Zstandard. `auto` sees that every
line is 5 bytes long here and compresses the digits by position, but one
longer number would end that. As integers,
`auto` stores the small differences between them in a few bits each, and
the width of the integers hardly matters. Write integers with a typed list
or `ByteData`, in little-endian order, which is the order openzl reads:

```dart
final readings = Int16List.fromList(temperatures);
final frame = openzl.encode(Uint8List.sublistView(readings));
```

`Int16List`, `Int32List` and the other typed lists use the platform's byte
order, which is little-endian on every platform Dart runs on. With
`ByteData`, pass `Endian.little`.

## Turn decimals into integers

The encoder has no transform for floating-point numbers. The 10,000
temperatures as 64-bit doubles take 80,000 bytes, and `auto` brings them
to 4,078 by tokenizing them: it stores each distinct double once and a
small index for each reading. Zstandard alone reaches 11,615. As integers
they take 3,791. When the values have a
fixed precision, scale them to integers first: hundredths of a degree,
cents instead of currency units, milliseconds instead of fractional
seconds.

```dart
final hundredths = Int32List.fromList([
  for (final t in celsius) (t * 100).round(),
]);
```

## Columns beat records

`transpose` helps when data comes as records, but splitting the records
into one array per field helps more, in separate frames or in one with the
`fields` graph. The 5,000 sensor records:

| Layout                                           |  Bytes | Frame bytes |
| ------------------------------------------------ | -----: | ----------: |
| Records, `auto`                                  | 40,000 |       3,023 |
| Records, `transpose` with `recordWidth: 8`       | 40,000 |       3,023 |
| Records, `zstd`                                  | 40,000 |      21,044 |
| Records, `fields` with `fields: [4, 2, 2]`       | 40,000 |       2,627 |
| Three columns, one `auto` frame each             | 40,000 | 47 + 1,551 + 1,049 = 2,647 |

`transpose` groups the bytes by position and may store each position in a
stream of its own, but it never reads a field as one number. Separate
frames do: the times, 10 seconds apart, become a constant step, and the
temperatures and humidities become small differences, whose low bytes
`auto` codes with Huffman or FSE. The `fields` graph does the same in one
frame, given the width of each field:

```dart
const sensors = OpenZLCodec(graph: OpenZLGraph.fields, fields: [4, 2, 2]);
final frame = sensors.encode(records); // time, temperature, humidity
```

Separate frames suit data that already comes as columns:

```dart
final frames = [
  openzl.encode(Uint8List.sublistView(times)), // Uint32List
  openzl.encode(Uint8List.sublistView(temperatures)), // Int16List
  openzl.encode(Uint8List.sublistView(humidities)), // Uint16List
];
```

Each frame is decoded on its own. To keep them in one file, write the
length of each frame before it; see
[Streams and files](streams-and-files.md#several-frames-in-one-file).

## Sort when order does not matter

Differences are small only when neighbors are close. 10,000 distinct IDs
below 100,000, stored as 32-bit integers in a scattered order, take 22,539
bytes; sorted, 6,072. If the order carries no meaning, such as a set of
IDs, sort before you compress.

## Keep each block uniform

The encoder chooses a graph for each 1 MiB block. A block that mixes a
header, some text and an array of numbers gets one compromise. Put
different kinds of data in different frames, or at least keep large arrays
together, so a block holds one kind.

[All guides](README.md) · Next: [Streams and files](streams-and-files.md)
