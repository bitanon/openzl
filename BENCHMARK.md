Throughput uses **uncompressed MiB/s** in both directions. Each codec restores the original bytes before timing starts.

#### 1 · OpenZL graph speed

Each cell shows **encode / decode** for one 1 MiB block. Bold marks the highest throughput in each direction.

| Graph       |                Text |            Counters |              Random |
| :---------- | ------------------: | ------------------: | ------------------: |
| `auto`      |  687.4 / **3058.0** |     1262.9 / 1403.5 |      773.9 / 2077.7 |
| `store`     | **1535.2** / 2110.0 | **1522.0** / 2118.2 | **1535.4** / 2084.5 |
| `bitpack`   |       326.6 / 448.8 | 1504.8 / **2217.0** | 1526.3 / **2200.1** |
| `delta32`   |      1111.6 / 798.7 |      1115.1 / 664.1 |      1132.0 / 765.0 |
| `transpose` |       411.1 / 713.6 |       464.9 / 649.9 |       433.9 / 745.5 |
| `lz4`       |     1093.3 / 2978.8 |      886.3 / 1540.0 |      755.0 / 2188.7 |
| `zstd`      |     1301.1 / 1821.4 |       251.5 / 461.2 |      605.7 / 1436.8 |

<details>
<summary>Default graph · encode / decode time per call by size</summary>

| Input |                Text |            Counters |                Random |
| :---- | ------------------: | ------------------: | --------------------: |
| 32 B  |    1 µs / 239.44 ns | 1.91 µs / 405.31 ns | 825.51 ns / 239.61 ns |
| 1 KiB |    2.91 µs / 785 ns |    4.06 µs / 1.5 µs |   3.28 µs / 996.49 ns |
| 1 MiB | 1.45 ms / 327.01 µs | 791.8 µs / 712.5 µs |    1.29 ms / 481.3 µs |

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
| **Text**     | OpenZL auto |      687.4 `█████▊··` | **3058.0** `████████` |
|              | Zstandard   |  **955.9** `████████` |      837.4 `██▎·····` |
|              | gzip        |      300.3 `██▌·····` |     1565.2 `████▏···` |
|              | zlib        |      302.2 `██▌·····` |     1675.4 `████▍···` |
| **Counters** | OpenZL auto | **1262.9** `████████` | **1403.5** `████████` |
|              | Zstandard   |      268.5 `█▊······` |      384.4 `██▎·····` |
|              | gzip        |       65.3 `▍·······` |      372.3 `██▏·····` |
|              | zlib        |       65.1 `▍·······` |      373.3 `██▏·····` |
| **Random**   | OpenZL auto |      773.9 `███████▎` | **2077.7** `████████` |
|              | Zstandard   |  **860.9** `████████` |     1006.5 `███▉····` |
|              | gzip        |       62.4 `▋·······` |     1367.9 `█████▎··` |
|              | zlib        |       62.4 `▋·······` |     1461.1 `█████▋··` |

**Inputs** · Repeated sensor text, consecutive little-endian 32-bit integers and pseudorandom bytes (seed 421).

**Settings** · OpenZL uses checksums and 4-byte records. Standalone Zstandard uses `archive` level 3 without a checksum. gzip and zlib use the `dart:io` defaults.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT; peak memory 154 MiB
