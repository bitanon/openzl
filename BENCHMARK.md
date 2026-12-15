Throughput uses **uncompressed MiB/s** in both directions. Each codec restores the original bytes before timing starts.

#### 1 · OpenZL graph speed

Each cell shows **encode / decode** for one 1 MiB block. Bold marks the highest throughput in each direction.

| Graph       |                Text |            Counters |              Random |
| :---------- | ------------------: | ------------------: | ------------------: |
| `auto`      |      697.9 / 3183.6 |     1330.5 / 1412.9 |      823.6 / 2212.7 |
| `store`     | **1632.9** / 2168.1 | **1600.8** / 2169.0 | **1621.0** / 2226.6 |
| `bitpack`   |       341.5 / 505.3 | 1574.8 / **2297.2** |     1596.0 / 2347.8 |
| `delta32`   |      1172.6 / 831.6 |      1207.7 / 698.3 |      1180.3 / 817.2 |
| `transpose` |       422.3 / 713.5 |       475.1 / 640.7 |       458.0 / 752.2 |
| `lz4`       | 1114.0 / **3183.7** |      929.9 / 1615.3 |  797.0 / **2354.3** |
| `zstd`      |     1367.4 / 1911.8 |       259.2 / 469.9 |      621.3 / 1534.8 |

<details>
<summary>Default graph · encode / decode time per call by size</summary>

| Input |                  Text |             Counters |               Random |
| :---- | --------------------: | -------------------: | -------------------: |
| 32 B  | 967.07 ns / 237.47 ns |  1.82 µs / 426.03 ns | 784.1 ns / 237.22 ns |
| 1 KiB |   2.77 µs / 789.96 ns |     3.92 µs / 1.5 µs |  3.16 µs / 998.74 ns |
| 1 MiB |   1.43 ms / 314.11 µs | 751.6 µs / 707.77 µs |  1.21 ms / 451.93 µs |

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
| **Text**     | OpenZL auto |      697.9 `█████▍··` | **3183.6** `████████` |
|              | Zstandard   | **1027.8** `████████` |      890.4 `██▎·····` |
|              | gzip        |      311.5 `██▍·····` |     1635.5 `████▏···` |
|              | zlib        |      311.0 `██▍·····` |     1696.0 `████▎···` |
| **Counters** | OpenZL auto | **1330.5** `████████` | **1412.9** `████████` |
|              | Zstandard   |      274.5 `█▋······` |      403.1 `██▎·····` |
|              | gzip        |       67.2 `▍·······` |      382.9 `██▏·····` |
|              | zlib        |       67.2 `▍·······` |      385.4 `██▏·····` |
| **Random**   | OpenZL auto |      823.6 `███████▎` | **2212.7** `████████` |
|              | Zstandard   |  **908.3** `████████` |     1077.5 `███▉····` |
|              | gzip        |       64.4 `▋·······` |     1539.5 `█████▋··` |
|              | zlib        |       64.4 `▋·······` |     1613.6 `█████▉··` |

**Inputs** · Repeated sensor text, consecutive little-endian 32-bit integers and pseudorandom bytes (seed 421).

**Settings** · OpenZL uses checksums and 4-byte records. Standalone Zstandard uses `archive` level 3 without a checksum. gzip and zlib use the `dart:io` defaults.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT; peak memory 145 MiB
