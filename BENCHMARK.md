Throughput uses **uncompressed MiB/s** in both directions. Each codec restores the original bytes before timing starts.

#### 1 · OpenZL graph speed

Each cell shows **encode / decode** for one 1 MiB block. Bold marks the highest throughput in each direction.

| Graph       |                Text |            Counters |              Random |
| :---------- | ------------------: | ------------------: | ------------------: |
| `auto`      |  666.5 / **2694.2** |      1087.0 / 889.8 |      736.5 / 1755.3 |
| `store`     | **1319.2** / 1731.4 | **1347.4** / 1768.6 | **1361.5** / 1746.2 |
| `bitpack`   |       150.3 / 340.2 | 1333.9 / **1844.2** | 1335.3 / **1828.8** |
| `delta32`   |       752.1 / 484.8 |       468.9 / 429.1 |       498.8 / 475.6 |
| `transpose` |       407.7 / 666.6 |       430.0 / 608.5 |       420.7 / 678.5 |
| `lz4`       |     1049.2 / 2678.7 |      816.4 / 1350.1 |      702.9 / 1787.6 |
| `zstd`      |      757.9 / 2617.0 |       120.4 / 223.2 |       439.2 / 802.8 |

<details>
<summary>Default graph · encode / decode time per call by size</summary>

| Input |                Text |            Counters |              Random |
| :---- | ------------------: | ------------------: | ------------------: |
| 32 B  | 1.49 µs / 242.11 ns | 3.75 µs / 446.21 ns |  1.01 µs / 240.7 ns |
| 1 KiB | 3.06 µs / 871.98 ns |    4.55 µs / 1.9 µs |   3.56 µs / 1.17 µs |
| 1 MiB |  1.5 ms / 371.17 µs | 919.95 µs / 1.12 ms | 1.36 ms / 569.71 µs |

</details>

#### 2 · Compression ratio

Original size (1 MiB) divided by complete frame size. **Bold** marks the smallest frames. Values below 1× indicate expansion.

| Codec            |                   Text |               Counters |                     Random |
| :--------------- | ---------------------: | ---------------------: | -------------------------: |
| OpenZL auto      |      249.54× · 4,202 B |   **21845.33×** · 48 B | **0.99998×** · 1,048,600 B |
| OpenZL store     | 0.99998× · 1,048,600 B | 0.99998× · 1,048,600 B | **0.99998×** · 1,048,600 B |
| OpenZL bitpack   |      1.14× · 917,536 B | 0.99997× · 1,048,608 B |     0.99997× · 1,048,608 B |
| OpenZL delta32   | 0.99996× · 1,048,613 B |      15.99× · 65,578 B |     0.99996× · 1,048,613 B |
| OpenZL transpose |      240.33× · 4,363 B |      122.93× · 8,530 B |     0.99997× · 1,048,612 B |
| OpenZL lz4       |      249.54× · 4,202 B | 0.99611× · 1,052,672 B |     0.99606× · 1,052,724 B |
| OpenZL zstd      |       5637.51× · 186 B |      1.41× · 743,489 B |     0.99994× · 1,048,636 B |
| Zstandard        |    **6553.6×** · 160 B |      1.41× · 743,462 B |     0.99997× · 1,048,609 B |
| gzip             |      334.47× · 3,135 B |      1.56× · 674,323 B |     0.99967× · 1,048,919 B |
| zlib             |      335.76× · 3,123 B |      1.56× · 674,311 B |     0.99968× · 1,048,907 B |

#### 3 · Codec throughput

Each codec receives the same 1 MiB input and decodes its own frame. Bars scale to the fastest codec for each input and direction.

| Input        | Codec       |        Encode (MiB/s) |        Decode (MiB/s) |
| :----------- | :---------- | --------------------: | --------------------: |
| **Text**     | OpenZL auto |      666.5 `██████▏·` |     2694.2 `████▉···` |
|              | Zstandard   |  **865.7** `████████` | **4450.5** `████████` |
|              | gzip        |      305.6 `██▉·····` |     1632.8 `██▉·····` |
|              | zlib        |      305.5 `██▉·····` |     1715.6 `███▏····` |
| **Counters** | OpenZL auto | **1087.0** `████████` |  **889.8** `████████` |
|              | Zstandard   |      131.2 `█·······` |      250.3 `██▎·····` |
|              | gzip        |       65.8 `▌·······` |      378.5 `███▍····` |
|              | zlib        |       65.9 `▌·······` |      375.4 `███▍····` |
| **Random**   | OpenZL auto |  **736.5** `████████` | **1755.3** `████████` |
|              | Zstandard   |      653.8 `███████▏` |     1497.5 `██████▉·` |
|              | gzip        |       63.4 `▊·······` |     1374.0 `██████▎·` |
|              | zlib        |       63.6 `▊·······` |     1432.8 `██████▌·` |

**Inputs** · Repeated sensor text, consecutive little-endian 32-bit integers and pseudorandom bytes (seed 421).

**Settings** · OpenZL uses checksums and 4-byte records. Standalone Zstandard uses `zstd_neo` level 3 without a checksum. gzip and zlib use the `dart:io` defaults.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT
