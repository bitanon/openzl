Throughput uses **uncompressed MiB/s** in both directions. Each codec restores the original bytes before timing starts.

#### 1 · OpenZL graph speed

Each cell shows **encode / decode** for one 1 MiB block. Bold marks the highest throughput in each direction.

| Graph       |                Text |             Counters |              Random |
| :---------- | ------------------: | -------------------: | ------------------: |
| `auto`      |      684.8 / 2987.8 |      1296.7 / 1231.5 |      759.3 / 1943.9 |
| `store`     | **1468.2** / 2079.4 | **1506.0** / 1924.5† | **1587.0** / 1997.2 |
| `bitpack`   |       330.2 / 465.7 |  1480.7 / **2091.7** |     1564.8 / 1997.1 |
| `delta32`   |      1145.7 / 802.2 |       1169.7 / 656.9 |      1143.8 / 738.4 |
| `transpose` |       392.2 / 667.0 |        442.4 / 589.7 |       417.7 / 678.4 |
| `fields`    |  531.4 / **3059.9** |       853.0 / 1323.3 |      409.7 / 2064.7 |
| `lz4`       |     1092.2 / 3009.7 |       899.0 / 1468.6 |  754.6 / **2102.8** |
| `zstd`      |     1319.8 / 1783.3 |        251.9 / 455.6 |      589.7 / 1405.6 |

<details>
<summary>Default graph · encode / decode time per call by size</summary>

| Input |                Text |             Counters |               Random |
| :---- | ------------------: | -------------------: | -------------------: |
| 32 B  | 1.01 µs / 242.06 ns |  1.94 µs / 410.92 ns | 817.8 ns / 241.53 ns |
| 1 KiB | 2.93 µs / 804.07 ns |     3.84 µs / 1.5 µs |  3.31 µs / 996.14 ns |
| 1 MiB | 1.46 ms / 334.69 µs | 771.2 µs / 812.04 µs |  1.32 ms / 514.42 µs |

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
| OpenZL fields    |      249.25× · 4,207 B |       19418.07× · 54 B | **0.99998×** · 1,048,600 B |
| OpenZL lz4       |      249.54× · 4,202 B | 0.99611× · 1,052,672 B |     0.99606× · 1,052,724 B |
| OpenZL zstd      |       5857.97× · 179 B |      1.51× · 693,264 B |     0.99994× · 1,048,636 B |
| Zstandard        |   **6853.44×** · 153 B |      1.51× · 693,237 B |     0.99997× · 1,048,609 B |
| gzip             |      334.47× · 3,135 B |      1.56× · 674,323 B |     0.99967× · 1,048,919 B |
| zlib             |      335.76× · 3,123 B |      1.56× · 674,311 B |     0.99968× · 1,048,907 B |

#### 3 · Codec throughput

Each codec receives the same 1 MiB input and decodes its own frame. Bars scale to the fastest codec for each input and direction.

| Input        | Codec       |        Encode (MiB/s) |        Decode (MiB/s) |
| :----------- | :---------- | --------------------: | --------------------: |
| **Text**     | OpenZL auto |      684.8 `█████▋··` | **2987.8** `████████` |
|              | Zstandard   |  **971.5** `████████` |      829.0 `██▎·····` |
|              | gzip        |      305.8 `██▌·····` |     1510.5 `████····` |
|              | zlib        |      305.1 `██▌·····` |     1596.8 `████▎···` |
| **Counters** | OpenZL auto | **1296.7** `████████` | **1231.5** `████████` |
|              | Zstandard   |      268.8 `█▋······` |      383.2 `██▌·····` |
|              | gzip        |       66.4 `▍·······` |      362.0 `██▍·····` |
|              | zlib        |       66.4 `▍·······` |      373.2 `██▍·····` |
| **Random**   | OpenZL auto |      759.3 `██████▋·` | **1943.9** `████████` |
|              | Zstandard   |  **910.3** `████████` |      985.5 `████····` |
|              | gzip        |       63.1 `▌·······` |     1387.1 `█████▊··` |
|              | zlib        |       62.6 `▌·······` |    1387.1† `█████▊··` |

**Inputs** · Repeated sensor text, consecutive little-endian 32-bit integers and pseudorandom bytes (seed 421).

**Settings** · OpenZL uses checksums and 4-byte records. Standalone Zstandard uses `archive` level 3 without a checksum. gzip and zlib use the `dart:io` defaults.

† Batch variation exceeded 10%. Treat these timings as approximate.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT; peak memory 145 MiB
