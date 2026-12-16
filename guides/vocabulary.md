# Vocabulary

The terms the guides, the API docs and the source use, in alphabetical
order.

| Term                    | Meaning                                                                                                                                             |
| ----------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Automatic selection** | `OpenZLGraph.auto`, the default: builds several plans for each block and keeps the smallest, headers included.                                      |
| **Bit packing**         | Stores each value in as few bits as the largest one needs. Bytes below 16 take 4 bits each.                                                         |
| **Block**               | Up to 1 MiB of the input, compressed with its own graph. A frame holds one or more blocks and ends with a zero byte.                                |
| **Block checksum**      | XXH3 of a block's compressed bytes, checked before any transform runs.                                                                              |
| **Constant**            | A transform that stores one element and a count. A block of identical bytes becomes a few bytes.                                                    |
| **Content checksum**    | XXH3 of a block's original bytes, checked after decoding.                                                                                           |
| **Delta**               | A transform that stores the difference between each number and the one before it. Steady counters become small or equal differences.                |
| **Entropy coding**      | Codes each symbol in fewer bits the more often it occurs, as Huffman and FSE do. openzl reads both from version 15 and writes both.                 |
| **Format version**      | The number in every frame header that says how the rest is laid out. openzl writes 28 and reads 8 to 28.                                            |
| **Frame**               | One complete compressed message: a header, the blocks and an end marker. `encode` writes one and `decode` reads one.                                |
| **Generic compression** | Compression that looks for repeated byte strings, such as Zstandard, gzip and LZ4, without knowing what the bytes mean.                             |
| **Graph**               | The transforms applied to a block, in order. The encoder writes chains, splits, Huffman, FSE and tokenize; the decoder also reads other graphs that join streams, such as Field LZ. |
| **Header checksum**     | One byte of XXH3 over the frame header.                                                                                                             |
| **Input limit**         | `maxInputSize`: the most bytes one conversion takes, as data to encode or a frame to decode. None by default.                                       |
| **LZ4**                 | A fast generic compressor. `auto` tries it on every block larger than a few bytes.                                                                  |
| **Numeric conversion**  | A transform that reads a byte stream as little-endian integers of 1, 2, 4 or 8 bytes, so later transforms work on numbers.                          |
| **Output limit**        | `maxOutputSize`: the most bytes a frame may decode to, 256 MiB by default. Checked before anything is allocated.                                    |
| **Plan**                | In the source, the encoder's description of one block: the stored streams and the transforms that restore it.                                       |
| **Private header**      | The few bytes a transform keeps for itself, such as the count of a constant or the first value of a delta.                                          |
| **Record**              | A fixed-size group of bytes that repeats, such as a 3-byte RGB pixel or a struct. `recordWidth` sets its size for `transpose`, and `fields` the size of each of its fields for `fields`.                      |
| **Reference library**   | Meta's OpenZL C library at the revision pinned in the README, the source of every expected frame in the tests.                                      |
| **Selector**            | A number that picks a graph in the C test helper, `tool/reference.c`. Not part of the format.                                                       |
| **Serial input**        | A frame's input as one plain run of bytes. OpenZL can also take several or typed inputs; openzl reads and writes serial only.                       |
| **Split**               | A block that stores several streams, such as one per byte position of a record, each compressed on its own, and a transform that joins them.       |
| **Stored stream**       | The bytes a block keeps after its transforms run, written as they are.                                                                              |
| **Stream**              | A sequence of bytes, numbers or records that flows from one transform to the next.                                                                  |
| **Struct conversion**   | A transform that groups a stream into records of a fixed width.                                                                                     |
| **Tokenize**            | A transform that stores the distinct values of a stream once, sorted, and for each element its index among them. Few repeated values become small indices. |
| **Transform**           | One reversible step, such as delta, bit packing or LZ4. The frame records each transform's ID, so any decoder knows how to undo it.                 |
| **Transpose**           | Rearranges records so that byte 0 of every record comes first, then byte 1, and so on. Columns of similar bytes compress better than mixed records. |
| **Varint**              | A variable-length integer: 7 bits per byte, small numbers in one byte. Frames use them for sizes and counts.                                        |
| **Work limit**          | The decoder's cap on transform work: eight times the output plus 64 KiB, each transform charged its bytes plus 4 KiB.                               |
| **XXH3**                | The fast non-cryptographic hash behind every checksum. It detects corruption, not tampering.                                                        |
| **ZigZag**              | A transform that maps signed numbers to unsigned ones, 0, -1, 1, -2 to 0, 1, 2, 3, so small negative differences pack into few bits.                |
| **Zstandard**           | A generic compressor, slower than LZ4 and usually smaller. `level` sets its effort, 3 by default; `auto` tries it last.                             |

[All guides](README.md)
