Throughput uses **uncompressed MiB/s** in both directions. Each codec restores the original bytes before timing starts.

#### 1 · OpenZL graph speed

Each cell shows **encode / decode** for one 1 MiB block. Bold marks the highest throughput in each direction.

| Graph       |                Text |            Counters |              Random |
| :---------- | ------------------: | ------------------: | ------------------: |
| `auto`      |      694.1 / 3147.6 |     1339.0 / 1500.0 |      806.1 / 2218.6 |
| `store`     | **1583.7** / 2231.2 | **1592.3** / 2255.0 | **1618.0** / 2213.4 |
| `bitpack`   |       335.9 / 486.7 | 1547.4 / **2327.1** |     1583.1 / 2329.8 |
| `delta32`   |      1154.3 / 844.4 |      1207.5 / 744.3 |      1201.6 / 838.3 |
| `transpose` |       415.7 / 710.9 |       473.8 / 664.1 |       453.8 / 740.9 |
| `lz4`       | 1100.9 / **3228.4** |      912.1 / 1659.1 |  796.1 / **2336.1** |
| `zstd`      |     1357.3 / 1914.2 |       255.3 / 489.9 |      619.8 / 1525.2 |

<details>
<summary>Default graph · encode / decode time per call by size</summary>

| Input |                Text |              Counters |              Random |
| :---- | ------------------: | --------------------: | ------------------: |
| 32 B  | 1.38 µs / 243.27 ns |    3.6 µs / 435.32 ns | 1.01 µs / 243.09 ns |
| 1 KiB | 3.04 µs / 796.68 ns |     4.47 µs / 1.46 µs | 3.42 µs / 995.59 ns |
| 1 MiB |  1.44 ms / 317.7 µs | 746.81 µs / 666.67 µs | 1.24 ms / 450.74 µs |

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
| **Text**     | OpenZL auto |      694.1 `█████▌··` | **3147.6** `████████` |
|              | Zstandard   | **1019.1** `████████` |      910.4 `██▍·····` |
|              | gzip        |      302.4 `██▍·····` |     1646.2 `████▏···` |
|              | zlib        |      302.5 `██▍·····` |     1763.8 `████▌···` |
| **Counters** | OpenZL auto | **1339.0** `████████` | **1500.0** `████████` |
|              | Zstandard   |      273.0 `█▋······` |      416.8 `██▎·····` |
|              | gzip        |       66.4 `▍·······` |      387.8 `██▏·····` |
|              | zlib        |       66.4 `▍·······` |      385.6 `██······` |
| **Random**   | OpenZL auto |      806.1 `███████▏` | **2218.6** `████████` |
|              | Zstandard   |  **897.6** `████████` |     1060.9 `███▉····` |
|              | gzip        |       63.3 `▋·······` |     1446.1 `█████▎··` |
|              | zlib        |       63.6 `▋·······` |     1540.6 `█████▌··` |

**Inputs** · Repeated sensor text, consecutive little-endian 32-bit integers and pseudorandom bytes (seed 421).

**Settings** · OpenZL uses checksums and 4-byte records. Standalone Zstandard uses `archive` level 3 without a checksum. gzip and zlib use the `dart:io` defaults.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT; peak memory 148 MiB
