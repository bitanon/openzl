# openzl guides

Guides for [openzl](https://pub.dev/packages/openzl), a pure Dart encoder
and decoder for Meta's OpenZL format. Start at the top if you are new; each
guide links to the next. For the API itself, see the
[API reference](https://pub.dev/documentation/openzl/latest/openzl/), and
for a summary, the [README](../README.md).

| Section     | Guide                                                     | What you will learn                                                                  |
| ----------- | --------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Start       | [Getting started](getting-started.md)                     | Install, compress and restore bytes, pick the options, handle errors                 |
| Start       | [How OpenZL works](how-openzl-works.md)                   | Format-aware compression, frames, blocks, and what the default graph tries           |
| How-to      | [Choosing a graph](choosing-a-graph.md)                   | Which graph fits text, numbers, records and compressed data, and how to measure      |
| How-to      | [Shaping data for compression](shaping-data.md)           | Binary integers, integers for decimals, columns, sorting: layouts that compress well |
| How-to      | [Streams and files](streams-and-files.md)                 | The codec and its converters, composing codecs, files, several frames in one file    |
| How-to      | [Decoding untrusted frames](untrusted-frames.md)          | Output, input and work limits, what each error means, authenticating frames          |
| How-to      | [Interoperability](interoperability.md)                   | Which frames cross between openzl and Meta's C library, and how that is checked      |
| Advanced    | [Performance and platforms](performance-and-platforms.md) | The cost of automatic selection, small and large inputs, the VM and the web          |
| Contributor | [Architecture](architecture.md)                           | The source layout, the encode and decode paths, and the rules that bound decoding    |
| Contributor | [Contributing](contributing.md)                           | Setup, the checks, the project's rules, CHANGELOG and docs                           |
| Contributor | [Testing](testing.md)                                     | Known answers from the C library, rejection tests, platforms, coverage, the C check  |
| Contributor | [Benchmarking](benchmarking.md)                           | The benchmark suite, previews, proving a speed change, refreshing the tables         |
| Reference   | [Vocabulary](vocabulary.md)                               | The terms the guides, the API docs and the source use                                |

The runnable programs are in
[example/](https://github.com/bitanon/openzl/tree/main/example):
`openzl_example.dart` is the README's Quickstart, and
`showcase_example.dart` compares openzl with Zstandard on several kinds of
data and shows how the decoder rejects bad frames.
