Each table measures 8 inputs of 1 MiB, from timestamps to random bytes. Speeds are **uncompressed MiB/s** in both directions, and every codec restores the original bytes before timing starts. The native rows call C libraries through FFI, for reference.

#### 1 · At a glance

OpenZL `auto` on each input, against the best ratio of the codecs besides OpenZL and against Zstandard 3, the pure-Dart Zstandard that OpenZL runs on its streams. **Bold** marks a win for OpenZL.

| Input      |  OpenZL ratio |       Best other ratio | Frame vs Zstandard 3 | Encode vs Zstandard 3 | Decode vs Zstandard 3 |
| :--------- | ------------: | ---------------------: | :------------------- | :-------------------- | :-------------------- |
| Timestamps |        **4×** |   2.54× (Zstandard 19) | **1.58× smaller**    | **1.44× faster**      | **2.9× faster**       |
| Counters   | **21845.33×** |          9.76× (bzip2) | **14442× smaller**   | **4.4× faster**       | **3.5× faster**       |
| Codes      |     **3.72×** |          3.66× (bzip2) | **1.96× smaller**    | 1.46× slower          | **1.16× faster**      |
| Readings   |     **9.13×** |          7.34× (bzip2) | **2.5× smaller**     | 3.2× slower           | about the same        |
| Records    |     **5.04×** |   2.43× (Zstandard 19) | **2.6× smaller**     | 1.45× slower          | **1.19× faster**      |
| Weights    |      **1.2×** |    1.08× (Zstandard 1) | **1.11× smaller**    | 2.9× slower           | 1.06× slower          |
| Logs       |         4.23× |          7.21× (bzip2) | same size            | 1.64× slower          | **1.32× faster**      |
| Random     |      0.99998× | 1× (Brotli 5 · native) | same size            | 1.19× slower          | **2.1× faster**       |

- Smaller frames than any codec besides OpenZL on 6 of 8 inputs, and smaller than Zstandard 3 on 6.
- Encodes faster than Zstandard 3 on 2 of 8 inputs and slower on 6; decodes faster on 6 and slower on 1.

#### 2 · Compression ratio

Original size divided by complete frame size, headers and checksums included. **Bold** marks the smallest frame of each input. Values below 1× mean the frame is larger than the input.

| Codec                     | Timestamps |      Counters |     Codes |  Readings |   Records |  Weights |      Logs |   Random |
| :------------------------ | ---------: | ------------: | --------: | --------: | --------: | -------: | --------: | -------: |
| OpenZL auto               |         4× |     21845.33× |     3.72× |     9.13× |     5.04× |     1.2× |     4.23× | 0.99998× |
| OpenZL auto · level 1     |         4× |     21845.33× |     3.72× |     9.11× |     5.03× |     1.2× |     4.29× | 0.99998× |
| OpenZL auto · level 9     |         4× |     21845.33× |     3.56× | **9.13×** |     5.03× |     1.2× |     4.95× | 0.99998× |
| OpenZL auto · level 19    |         4× |     21845.33× |     3.66× |      9.1× |     4.98× |     1.2× |     5.96× | 0.99998× |
| OpenZL auto · no checksum |     **4×** | **26886.56×** | **3.72×** |     9.13× |     5.04× | **1.2×** |     4.23× | 0.99999× |
| OpenZL store              |   0.99998× |      0.99998× |  0.99998× |  0.99998× |  0.99998× | 0.99998× |  0.99998× | 0.99998× |
| OpenZL bitpack            |   0.99997× |      0.99997× |  0.99997× |  0.99997× |  0.99997× | 0.99997× |     1.14× | 0.99997× |
| OpenZL delta32            |   0.99996× |        15.99× |     1.07× |        2× |  0.99996× | 0.99996× |  0.99996× | 0.99996× |
| OpenZL transpose          |      3.76× |       122.93× |      1.2× |     3.16× |     4.51× |     1.2× |     4.23× | 0.99997× |
| OpenZL fields             |         4× |     19418.07× |     3.72× |     9.13× | **5.05×** |     1.2× |     4.23× | 0.99998× |
| OpenZL lz4                |      1.32× |      0.99611× |     1.34× |     1.47× |     1.39× | 0.99606× |     2.61× | 0.99606× |
| OpenZL zstd               |      2.54× |         1.51× |     1.89× |     3.61× |      1.9× |    1.08× |     4.23× | 0.99994× |
| Zstandard 1               |      1.76× |         1.55× |     1.13× |     3.21× |     1.95× |    1.08× |     4.29× | 0.99997× |
| Zstandard 3               |      2.54× |         1.51× |      1.9× |      3.6× |      1.9× |    1.08× |     4.23× | 0.99997× |
| Zstandard 19              |      2.54× |         4.63× |     2.73× |     4.41× |     2.43× |    1.08× |     5.96× | 0.99997× |
| Brotli 5                  |      1.94× |         1.51× |     2.51× |     3.36× |     1.75× |    1.08× |     4.06× | 0.99998× |
| LZ4                       |      1.32× |      0.99999× |  0.99999× |  0.99999× |     1.25× | 0.99999× |     2.62× | 0.99999× |
| zlib                      |      2.11× |         2.89× |     2.53× |     3.92× |     2.09× |    1.08× |     4.66× | 0.99969× |
| bzip2                     |      1.51× |         9.76× |     3.66× |     7.34× |     2.05× |    1.05× | **7.21×** | 0.99545× |
| Zstandard 3 · native      |      2.54× |         1.51× |      1.9× |     3.58× |      1.9× |    1.08× |     4.22× | 0.99997× |
| Brotli 5 · native         |       2.5× |         3.54× |     2.36× |     3.94× |     2.42× |    1.08× |     4.75× |   **1×** |
| LZ4 · native              |      1.31× |      0.99993× |     1.06× |     2.15× |     1.37× | 0.99993× |     2.68× | 0.99993× |
| zlib · native             |       2.1× |         1.56× |     2.49× |     3.88× |     1.87× |    1.08× |     4.73× | 0.99968× |

<details>
<summary>Frame sizes in bytes</summary>

| Codec                     | Timestamps |  Counters |     Codes |  Readings |   Records |   Weights |      Logs |    Random |
| :------------------------ | ---------: | --------: | --------: | --------: | --------: | --------: | --------: | --------: |
| OpenZL auto               |    262,197 |        48 |   281,626 |   114,855 |   208,250 |   875,375 |   247,948 | 1,048,600 |
| OpenZL auto · level 1     |    262,197 |        48 |   281,626 |   115,050 |   208,393 |   875,375 |   244,584 | 1,048,600 |
| OpenZL auto · level 9     |    262,197 |        48 |   294,774 |   114,798 |   208,419 |   875,375 |   211,844 | 1,048,600 |
| OpenZL auto · level 19    |    262,197 |        48 |   286,614 |   115,174 |   210,490 |   875,375 |   175,853 | 1,048,600 |
| OpenZL auto · no checksum |    262,188 |        39 |   281,617 |   114,846 |   208,241 |   875,366 |   247,939 | 1,048,591 |
| OpenZL store              |  1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 |
| OpenZL bitpack            |  1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 |   917,536 | 1,048,608 |
| OpenZL delta32            |  1,048,613 |    65,578 |   983,078 |   524,327 | 1,048,613 | 1,048,613 | 1,048,613 | 1,048,613 |
| OpenZL transpose          |    278,762 |     8,530 |   870,432 |   332,059 |   232,606 |   875,375 |   247,956 | 1,048,612 |
| OpenZL fields             |    262,203 |        54 |   281,635 |   114,862 |   207,559 |   875,380 |   247,953 | 1,048,600 |
| OpenZL lz4                |    793,976 | 1,052,672 |   784,139 |   714,248 |   753,772 | 1,052,724 |   401,050 | 1,052,724 |
| OpenZL zstd               |    413,636 |   693,264 |   555,315 |   290,679 |   550,594 |   971,437 |   247,948 | 1,048,636 |
| Zstandard 1               |    596,767 |   677,594 |   924,295 |   326,954 |   538,483 |   970,547 |   244,556 | 1,048,609 |
| Zstandard 3               |    413,352 |   693,237 |   553,121 |   291,283 |   550,567 |   970,677 |   247,921 | 1,048,609 |
| Zstandard 19              |    412,649 |   226,531 |   384,238 |   237,988 |   432,263 |   971,218 |   175,826 | 1,048,609 |
| Brotli 5                  |    540,543 |   692,681 |   417,243 |   311,784 |   597,673 |   970,629 |   258,501 | 1,048,602 |
| LZ4                       |    795,664 | 1,048,591 | 1,048,591 | 1,048,591 |   841,145 | 1,048,591 |   400,406 | 1,048,591 |
| zlib                      |    497,965 |   362,577 |   413,790 |   267,181 |   500,891 |   972,623 |   225,230 | 1,048,902 |
| bzip2                     |    694,346 |   107,388 |   286,156 |   142,903 |   511,556 |   996,178 |   145,518 | 1,053,368 |
| Zstandard 3 · native      |    413,179 |   693,237 |   552,892 |   293,017 |   550,567 |   970,547 |   248,205 | 1,048,609 |
| Brotli 5 · native         |    418,817 |   296,393 |   443,874 |   266,202 |   433,296 |   970,573 |   220,898 | 1,048,581 |
| LZ4 · native              |    799,698 | 1,048,651 |   985,963 |   487,130 |   767,349 | 1,048,651 |   391,237 | 1,048,651 |
| zlib · native             |    498,180 |   674,311 |   421,812 |   270,087 |   560,170 |   971,751 |   221,910 | 1,048,907 |

</details>

#### 3 · Encode speed (MiB/s)

Uncompressed MiB/s on one 1 MiB block. **Bold** marks the fastest pure-Dart codec of each input.

| Codec                     | Timestamps |   Counters |      Codes |   Readings |    Records |    Weights |       Logs |     Random |
| :------------------------ | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: |
| OpenZL auto               |      121.4 |     1211.6 |       50.5 |       40.4 |       45.4 |      103.0 |       89.6 |      684.5 |
| OpenZL auto · level 1     |      124.1 |     1232.3 |       52.0 |       61.7 |       46.9 |      104.7 |      110.1 |      691.6 |
| OpenZL auto · level 9     |       93.3 |     1221.4 |       34.8 |       25.8 |       23.9 |       91.1 |       24.0 |      702.1 |
| OpenZL auto · level 19    |       46.6 |     1224.3 |       5.20 |       7.65 |       6.27 |       52.3 |       2.89 |      688.4 |
| OpenZL auto · no checksum |      124.3 |     1410.1 |       51.1 |       40.7 |       46.0 |      102.6 |       89.2 |      829.4 |
| OpenZL store              | **1588.2** | **1581.9** | **1599.1** | **1566.4** | **1467.9** | **1566.3** | **1495.3** |     1450.4 |
| OpenZL bitpack            |     1565.7 |     1527.3 |     1570.8 |     1539.5 |     1454.0 |     1488.4 |      326.0 | **1467.6** |
| OpenZL delta32            |     1171.8 |     1166.6 |      431.7 |      692.8 |     1030.1 |     1106.5 |     1084.8 |     1082.9 |
| OpenZL transpose          |      144.8 |      474.1 |       91.6 |       57.3 |       55.6 |      145.7 |       81.8 |      421.1 |
| OpenZL fields             |      117.6 |      863.9 |       49.7 |       40.2 |       51.8 |       93.7 |       80.4 |      328.3 |
| OpenZL lz4                |      162.7 |      888.5 |      285.0 |      268.3 |      139.8 |      721.2 |      249.8 |      742.7 |
| OpenZL zstd               |       82.5 |      259.1 |       70.1 |      127.1 |       64.9 |      217.5 |      149.9 |      579.9 |
| Zstandard 1               |      153.7 |      352.6 |      165.8 |      161.5 |      138.2 |      351.5 |      207.1 |     1188.9 |
| Zstandard 3               |       84.2 |      276.5 |       73.7 |      128.0 |       65.8 |      294.1 |      147.3 |      815.0 |
| Zstandard 19              |       4.02 |       3.79 |       3.32 |       3.48 |       3.51 |       5.89 |       2.70 |       6.75 |
| Brotli 5                  |       39.4 |       30.9 |       44.6 |       53.1 |       33.9 |       25.7 |       56.7 |       29.6 |
| LZ4                       |      132.6 |      926.5 |      916.6 |     1103.0 |      218.8 |      914.3 |      182.3 |      932.9 |
| zlib                      |       11.3 |       7.92 |       15.2 |       27.3 |       11.5 |       17.4 |       28.1 |       27.3 |
| bzip2                     |       6.75 |       6.10 |       11.0 |       14.1 |       6.83 |       5.53 |       11.2 |       5.19 |
| Zstandard 3 · native      |      182.8 |      539.4 |      141.8 |      239.3 |      138.7 |      608.0 |      270.6 |     1063.0 |
| Brotli 5 · native         |       35.6 |       26.2 |       35.4 |       53.3 |       29.1 |      130.9 |       54.1 |      245.6 |
| LZ4 · native              |      590.9 |     1163.0 |      557.8 |      548.5 |      556.4 |     1217.5 |      664.4 |    1143.2† |
| zlib · native             |       25.5 |       65.5 |       33.8 |       70.2 |       32.2 |       54.9 |       56.4 |       62.0 |

#### 4 · Decode speed (MiB/s)

Uncompressed MiB/s on one 1 MiB block. **Bold** marks the fastest pure-Dart codec of each input.

| Codec                     | Timestamps |   Counters |      Codes |   Readings |    Records |    Weights |       Logs |     Random |
| :------------------------ | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: |
| OpenZL auto               |      985.8 |     1398.2 |      382.0 |      370.7 |      372.7 |      363.2 |      543.4 |     2151.6 |
| OpenZL auto · level 1     |      970.0 |     1432.2 |      387.3 |      384.9 |      364.2 |      366.0 |      590.5 |     2103.0 |
| OpenZL auto · level 9     |      987.2 |     1430.9 |      569.7 |      367.7 |      378.1 |      365.9 |      643.2 |     2124.0 |
| OpenZL auto · level 19    |      982.4 |     1395.2 |      614.7 |      381.1 |      325.9 |      361.0 |      733.7 |     2120.1 |
| OpenZL auto · no checksum |     1117.4 |     1652.9 |      414.7 |      389.6 |      381.5 |      394.1 |      593.0 | **4385.1** |
| OpenZL store              |     2075.3 |     2184.2 |     2211.7 |     2192.0 |     2036.3 |     2072.9 | **2183.9** |     2156.0 |
| OpenZL bitpack            | **2145.9** | **2264.1** | **2235.0** | **2245.8** | **2113.1** | **2139.4** |      496.9 |     2205.9 |
| OpenZL delta32            |      775.4 |      685.3 |      342.8 |      518.6 |      737.9 |      739.5 |      794.3 |      796.4 |
| OpenZL transpose          |      365.3 |      627.0 |      225.1 |      223.1 |      470.8 |      364.3 |      279.0 |      505.1 |
| OpenZL fields             |      988.4 |     1391.9 |      392.4 |      367.1 |      404.6 |      362.5 |      547.5 |     2184.6 |
| OpenZL lz4                |      143.1 |     1592.8 |      240.0 |      158.9 |      337.7 |     2098.1 |      437.2 |     2175.9 |
| OpenZL zstd               |      394.4 |      475.3 |      366.1 |      438.6 |      383.7 |      416.1 |      545.7 |     1436.9 |
| Zstandard 1               |      339.6 |      439.0 |      393.5 |      393.4 |      352.7 |      430.6 |      478.7 |     1342.0 |
| Zstandard 3               |      339.5 |      394.6 |      330.3 |      366.6 |      312.7 |      383.7 |      411.4 |     1008.6 |
| Zstandard 19              |      341.1 |      167.0 |      234.5 |      342.0 |      257.6 |      345.6 |      512.1 |     1009.4 |
| Brotli 5                  |      187.0 |      242.2 |      154.7 |      166.8 |      156.1 |      166.8 |      261.5 |     3588.7 |
| LZ4                       |       83.2 |     1107.3 |     1120.3 |     1116.1 |      214.5 |     1038.2 |      231.5 |     1065.8 |
| zlib                      |       95.2 |       63.6 |      144.1 |      190.3 |      110.9 |      123.3 |      260.5 |     2133.7 |
| bzip2                     |       13.7 |       21.3 |       25.7 |       31.9 |       15.9 |       10.7 |       31.2 |       10.7 |
| Zstandard 3 · native      |      396.8 |      739.3 |      467.6 |      510.3 |      516.6 |      615.5 |      549.4 |     1426.2 |
| Brotli 5 · native         |      451.5 |      361.4 |      325.0 |      463.3 |      272.4 |      184.3 |      565.3 |     1651.4 |
| LZ4 · native              |      727.9 |     1696.8 |     1403.3 |     1379.0 |     1243.6 |     1629.7 |     1406.5 |    1648.7† |
| zlib · native             |      443.0 |      380.1 |      532.6 |      689.2 |      430.9 |      340.0 |      688.1 |     1354.1 |

#### 5 · Small inputs: compression ratio

The first 1 KiB and 32 B of each input. **Bold** marks the smallest frame.

| Size  | Codec                | Timestamps |   Counters |     Codes |   Readings |   Records |   Weights |      Logs |       Random |
| :---- | :------------------- | ---------: | ---------: | --------: | ---------: | --------: | --------: | --------: | -----------: |
| 1 KiB | OpenZL auto          |  **3.34×** | **22.26×** | **1.04×** |  **2.45×** | **1.61×** |    0.979× |     2.59× |       0.979× |
|       | Zstandard 3          |      2.32× |      2.46× |  0.99129× |      2.38× |     1.58× | **1.02×** | **2.78×** | **0.99129×** |
|       | Zstandard 3 · native |       2.3× |      2.44× |    0.988× |      2.36× |     1.57× |     1.02× |     2.75× |       0.988× |
| 32 B  | OpenZL auto          |     0.615× |   **0.8×** |    0.615× |     0.627× |    0.615× |    0.615× |    0.615× |       0.615× |
|       | Zstandard 3          |  **0.78×** |      0.78× | **0.78×** | **0.865×** | **0.78×** | **0.78×** | **0.78×** |    **0.78×** |
|       | Zstandard 3 · native |     0.727× |     0.727× |    0.727× |       0.8× |    0.727× |    0.727× |    0.727× |       0.727× |

#### 6 · Small inputs: encode time

Time per call. **Bold** marks the fastest pure-Dart codec.

| Size  | Codec                |    Timestamps |    Counters |        Codes |     Readings |       Records |       Weights |         Logs |        Random |
| :---- | :------------------- | ------------: | ----------: | -----------: | -----------: | ------------: | ------------: | -----------: | ------------: |
| 1 KiB | OpenZL auto          |  **29.95 µs** | **3.97 µs** | **39.13 µs** | **34.01 µs** |  **33.58 µs** |   **3.44 µs** | **28.39 µs** |   **3.46 µs** |
|       | Zstandard 3          |     611.26 µs |   616.23 µs |    611.33 µs |    622.84 µs |     599.93 µs |     574.46 µs |    574.21 µs |      570.6 µs |
|       | Zstandard 3 · native |     172.14 µs |   168.76 µs |    178.47 µs |    178.96 µs |     175.46 µs |     173.58 µs |    174.41 µs |     168.48 µs |
| 32 B  | OpenZL auto          | **819.63 ns** | **1.89 µs** |   **1.1 µs** |  **1.29 µs** | **825.44 ns** | **808.42 ns** |   **1.9 µs** | **834.08 ns** |
|       | Zstandard 3          |     562.24 µs |   578.56 µs |    570.06 µs |    571.34 µs |     595.15 µs |     586.76 µs |    589.71 µs |     597.95 µs |
|       | Zstandard 3 · native |     169.73 µs |   161.29 µs |    161.63 µs |     174.4 µs |     170.52 µs |      167.7 µs |    167.17 µs |     177.85 µs |

#### 7 · Small inputs: decode time

Time per call. **Bold** marks the fastest pure-Dart codec.

| Size  | Codec                |    Timestamps |      Counters |         Codes |      Readings |       Records |       Weights |          Logs |       Random |
| :---- | :------------------- | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: | -----------: |
| 1 KiB | OpenZL auto          |   **1.77 µs** |   **1.47 µs** |   **2.69 µs** |   **9.66 µs** |   **9.12 µs** |   **1.01 µs** |   **6.53 µs** |  **1.01 µs** |
|       | Zstandard 3          |      43.53 µs |      45.09 µs |       36.7 µs |      46.52 µs |      46.79 µs |      45.57 µs |       44.5 µs |     37.56 µs |
|       | Zstandard 3 · native |      11.01 µs |      11.37 µs |       8.88 µs |      13.97 µs |      12.82 µs |      11.57 µs |      11.93 µs |      9.27 µs |
| 32 B  | OpenZL auto          | **246.36 ns** | **422.45 ns** | **245.64 ns** | **773.45 ns** | **246.38 ns** | **246.22 ns** | **246.73 ns** | **247.3 ns** |
|       | Zstandard 3          |      36.72 µs |      36.12 µs |      36.15 µs |         39 µs |      36.41 µs |      36.59 µs |       36.1 µs |     36.38 µs |
|       | Zstandard 3 · native |       8.65 µs |       8.52 µs |        8.6 µs |       8.58 µs |      9.15 µs† |       9.59 µs |      8.88 µs† |      8.15 µs |

**Inputs** · Each input comes from seed 421. Timestamps: 64-bit microsecond times about a second apart; Counters: consecutive 32-bit integers; Codes: 300 distinct 32-bit codes in random order; Readings: a float32 sensor walk in steps of 0.01; Records: 16-byte rows of an ID, a time, a kind, flags and a float32 value; Weights: normally distributed float32 weights; Logs: web server access log lines; Random: random bytes.

**Settings** · OpenZL writes checksums and compresses at level 3 unless a row says otherwise; `transpose` and `fields` get each input's record layout. Zstandard writes no checksum, and the other codecs use their defaults.

**Codecs** · Zstandard, zlib and bzip2 come from `archive`, Brotli from `brotli_fast` and LZ4 from `dart_lz4`, all in pure Dart. The native rows call C through `es_compression`, and zlib through `dart:io`.

- **archive** : https://pub.dev/packages/archive
- **brotli_fast** : https://pub.dev/packages/brotli_fast
- **dart_lz4** : https://pub.dev/packages/dart_lz4
- **es_compression** : https://pub.dev/packages/es_compression

† Batch variation exceeded 10%. Treat these timings as approximate.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.4 (stable) (Tue Dec 15 00:00:34 2026 -0800) on "windows_x64", AOT; peak memory 327 MiB
