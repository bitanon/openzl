Throughput uses **uncompressed MiB/s** in both directions. Each codec restores the original bytes before timing starts.

#### 1 · OpenZL graph speed

Each cell shows **encode / decode** for one 1 MiB block. Bold marks the highest throughput in each direction.

| Graph       |                Text |            Counters |              Random |
| :---------- | ------------------: | ------------------: | ------------------: |
| `auto`      |      699.2 / 3256.7 |     1324.0 / 1527.4 |      808.0 / 2305.5 |
| `store`     | **1532.9** / 2239.8 | **1548.8** / 2269.1 | **1589.4** / 2319.9 |
| `bitpack`   |       333.5 / 500.6 | 1530.6 / **2367.7** | 1561.7 / **2441.5** |
| `delta32`   |      1183.4 / 862.0 |      1199.0 / 728.2 |      1225.3 / 857.7 |
| `transpose` |       422.3 / 719.1 |       470.2 / 663.5 |       457.2 / 751.7 |
| `lz4`       | 1091.7 / **3288.1** |      940.5 / 1604.3 |      796.1 / 2422.6 |
| `zstd`      |     1345.1 / 1947.8 |       256.8 / 484.6 |      629.1 / 1596.1 |

<details>
<summary>Default graph · encode / decode time per call by size</summary>

| Input |                Text |              Counters |              Random |
| :---- | ------------------: | --------------------: | ------------------: |
| 32 B  |  1.4 µs / 239.64 ns |   3.59 µs / 438.87 ns | 1.01 µs / 240.63 ns |
| 1 KiB | 3.03 µs / 815.81 ns |      4.55 µs / 1.5 µs |  3.5 µs / 995.56 ns |
| 1 MiB | 1.43 ms / 307.06 µs | 755.27 µs / 654.71 µs | 1.24 ms / 433.75 µs |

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
| OpenZL zstd      |       5857.97× · 179 B |      1.51× · 693,264 B |     0.99994× · 1,048,636 B |
| Zstandard        |   **6853.44×** · 153 B |      1.51× · 693,237 B |     0.99997× · 1,048,609 B |
| gzip             |      334.47× · 3,135 B |      1.56× · 674,323 B |     0.99967× · 1,048,919 B |
| zlib             |      335.76× · 3,123 B |      1.56× · 674,311 B |     0.99968× · 1,048,907 B |

#### 3 · Codec throughput

Each codec receives the same 1 MiB input and decodes its own frame. Bars scale to the fastest codec for each input and direction.

| Input        | Codec       |        Encode (MiB/s) |        Decode (MiB/s) |
| :----------- | :---------- | --------------------: | --------------------: |
| **Text**     | OpenZL auto |      699.2 `█████▋··` | **3256.7** `████████` |
|              | Zstandard   |  **997.7** `████████` |      940.3 `██▎·····` |
|              | gzip        |      303.0 `██▍·····` |     1683.1 `████▏···` |
|              | zlib        |      301.3 `██▍·····` |     1775.8 `████▍···` |
| **Counters** | OpenZL auto | **1324.0** `████████` | **1527.4** `████████` |
|              | Zstandard   |      273.3 `█▋······` |      414.2 `██▏·····` |
|              | gzip        |       66.4 `▍·······` |      384.0 `██······` |
|              | zlib        |       66.3 `▍·······` |      386.1 `██······` |
| **Random**   | OpenZL auto |      808.0 `██████▉·` | **2305.5** `████████` |
|              | Zstandard   |  **937.1** `████████` |     1129.3 `███▉····` |
|              | gzip        |       63.5 `▌·······` |     1588.7 `█████▌··` |
|              | zlib        |       63.6 `▌·······` |     1647.6 `█████▊··` |

**Inputs** · Repeated sensor text, consecutive little-endian 32-bit integers and pseudorandom bytes (seed 421).

**Settings** · OpenZL uses checksums and 4-byte records. Standalone Zstandard uses `archive` level 3 without a checksum. gzip and zlib use the `dart:io` defaults.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT; peak memory 154 MiB
