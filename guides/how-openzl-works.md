# How OpenZL works

This guide explains the ideas behind openzl in plain words: what a frame
holds, how a block is compressed, and why that beats a generic compressor
on numbers. The [vocabulary](vocabulary.md) defines each term.

## Generic and format-aware compression

Zstandard, gzip and LZ4 find byte strings that occurred before and replace
them with a short reference back. That works well on text and on any data
that repeats itself. It does little for a list of numbers in which no value
repeats, such as timestamps that grow by one minute each.

[OpenZL](https://github.com/meta/openzl), from Meta, adds steps that
understand the shape of the data first. Read the bytes as 32-bit integers,
store the difference between each integer and the one before, and the
timestamps become the same small number again and again. That small,
repetitive list compresses to almost nothing. Each step is a **transform**,
and the chain of transforms is a **graph**.

## A frame

`openzl.encode` writes one **frame**, the unit you store or send:

| Part         | What it holds                                                                          |
| ------------ | -------------------------------------------------------------------------------------- |
| Header       | The magic number and format version, flags, the input, its size and a header checksum. |
| Blocks       | The data, in blocks of up to 1 MiB, each compressed on its own.                        |
| End          | A zero byte that ends the list of blocks.                                              |

With checksums on, each block also carries XXH3 checksums of its
compressed bytes and of the bytes it restores to. The decoder checks them
and throws `FormatException` on a mismatch.

## A block

Each block records its own graph: the transforms the encoder applied, with
a few bytes of settings for each, and the streams that are left at the
end. Most graphs are a chain that leaves one stream; a split leaves one
stream per part, such as each byte position of a record, and records the
transform that joins them. The decoder reads that list and undoes the
transforms in reverse order. That is why `openzl.decode` needs no options:
everything it needs is in the frame.

Because every block chooses on its own, a file whose first megabyte is
numbers and whose second is text can use a numeric graph for one block and
Zstandard for the other.

## What the default graph tries

`OpenZLGraph.auto` builds several candidates for each block, measures each
one with its headers, and keeps the smallest:

1. **Stored.** The bytes as they are. Blocks of 8 bytes or less stay
   stored.
2. **Constant.** One byte repeated: stored once with a count.
3. **LZ4.** For repeated strings, as in text.
4. **Bit packing.** When the largest byte needs fewer than 8 bits, every
   byte is stored in that many bits.
5. **Numbers.** The block read as 32-, 16-, 8- and 64-bit integers. A
   constant step becomes the first value, the step and a count. Otherwise
   the differences are bit packed: ZigZag encoded, so small negative steps
   become small numbers too, or, when they all lie in a narrow range away
   from zero, as offsets from the smallest one.
6. **Huffman or FSE.** For blocks of 4 KiB or more whose bytes are uneven
   in frequency but repeat few strings: each byte value gets a code whose
   length suits how often it occurs. Huffman codes take whole bits; FSE
   spends fractions of a bit, so it wins where one byte value dominates,
   and replaces Huffman when it saves a thirty-second. The differences
   between the bytes are tried the same way: in one channel of an image or
   of 8-bit sound, each byte is close to the one before. When they win, the
   block holds single bytes, so columns and tokens are not tried.
7. **Zstandard.** Tried last, on blocks of 256 bytes or more that the
   candidates above shrink less than 16 times. For blocks of 4 KiB or more
   that look like 16, 32 or 64-bit integers, it also compresses them with
   their bytes grouped by position, as differences, or both.
8. **Columns.** For the same integers, the bytes at each position of an
   integer, or of the differences between integers, go to a stream of
   their own, and each stream gets its own candidate from this list. The
   high bytes of small numbers are often constant, and the low bytes suit
   Huffman or FSE. Values that differ as widely as they range, such as
   most floats, are split only this way, in records of 2, 4 or 8 bytes as
   the first 4 KiB suggest: the exponents of floats repeat few values even
   where their fractions look random.
9. **Tokens.** For blocks of 4 KiB or more of 16, 32 or 64-bit integers
   that repeat few values, such as status codes or prices: the distinct
   values, sorted, and for each integer its index among them, one byte for
   up to 256 values and two for more. Each of the two streams gets its own
   candidate from this list. Sorting keeps nearby values at nearby
   indices, so a walk through the values takes small steps through the
   indices.
10. **Records.** For blocks of 4 KiB or more whose bytes repeat at a
    distance of 3, 5 to 7 or 9 to 64 bytes, the width of their records:
    each record is cut into fields of 1, 2, 4 or 8 bytes, and each field
    gets its own candidate from this list. Bytes after the last whole
    record are stored beside them.

Records come before the other candidates. Eight windows of 512 bytes, from
the start of the block to its end, show the width, and a sixteenth of the
records, 256 to 1024 of them, which fields would take the fewest bits. The
fields are built only when that estimate clearly beats what the other
candidates make of 16 KiB of the records, and those do not already shrink
them 16 times. If the fields then save a
quarter, the other candidates are not built for the whole block, so a
block of records often encodes faster than it would without the search.
They are built all the same if three quarters of the records repeat an
earlier one whole, since each field would code those repeats again.

The first 16 KiB of a block decide which shape of Zstandard or columns to
build for the whole block, columns only if they win there by a sixteenth,
since Zstandard finds more repeats in the whole block. A block may also
start unlike the rest, as a program does with its header. LZ4 has run on
the whole block by then, so when it did better there than on the start,
Zstandard is expected to do so too. The first 8 KiB decide the width of the
tokens, and whether to build them at all; if they hold too many values, but
some repeat, the first 64 KiB decide.
Entropy coding, Zstandard, columns and tokens decode more slowly, so each
is kept only when it is a sixteenth smaller than the best so far. The first
32 differences decide whether a numeric candidate is worth building at
all, so the cost of trying stays low. If nothing beats the stored bytes,
the block is stored, and a frame grows by only its header and checksums.

## The timestamps, step by step

The [Quickstart](../README.md#-quickstart) compresses 1000 timestamps one
minute apart. The default graph reads them as 32-bit integers and finds the
same step, 60, between each pair. The block then holds:

- the first timestamp, 1767225600;
- the step, 60, once;
- the count, 999.

To decode, the decoder repeats the step 999 times, then adds the steps up
from the first timestamp. 4000 bytes become a 46-byte frame, most of it
header, transform settings and checksums.

## What openzl does not do

openzl writes and reads a subset of the OpenZL format: one input per frame,
a chain of transforms per block or a split into byte positions (the decoder
also reads other graphs that join streams, such as Field LZ's), and the
standard transforms listed in the
[README](../README.md#-compatibility-and-limits). Meta's C library can do
more: other branching graphs, custom transforms, trained dictionaries, and
several or typed inputs per frame. Frames that use those features raise `FormatException` here. [Interoperability](interoperability.md)
has the details.

[All guides](README.md) · Next: [Choosing a graph](choosing-a-graph.md)
