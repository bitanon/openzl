Each table measures 8 inputs of 1 MiB, from timestamps to random bytes. Speeds are **uncompressed MiB/s** in both directions, and every codec restores the original bytes before timing starts. The native rows call C libraries through FFI, for reference.

#### 1 · At a glance

OpenZL `auto` on each input, against the best ratio of the codecs besides OpenZL and against Zstandard 3, the pure-Dart Zstandard that OpenZL runs on its streams. **Bold** marks a win for OpenZL.

| Input      |  OpenZL ratio |       Best other ratio | Frame vs Zstandard 3 | Encode vs Zstandard 3 | Decode vs Zstandard 3 |
| :--------- | ------------: | ---------------------: | :------------------- | :-------------------- | :-------------------- |
| Timestamps |        **4×** |   2.54× (Zstandard 19) | **1.58× smaller**    | **1.51× faster**      | **2.9× faster**       |
| Counters   | **21845.33×** |          9.76× (bzip2) | **14442× smaller**   | **4.9× faster**       | **3.6× faster**       |
| Codes      |     **3.72×** |          3.66× (bzip2) | **1.96× smaller**    | 1.44× slower          | **1.19× faster**      |
| Readings   |     **9.13×** |          7.34× (bzip2) | **2.5× smaller**     | 3.1× slower           | about the same        |
| Records    |     **2.77×** |   2.43× (Zstandard 19) | **1.46× smaller**    | 1.98× slower          | **1.44× faster**      |
| Weights    |      **1.2×** |    1.08× (Zstandard 1) | **1.11× smaller**    | 2.8× slower           | 1.08× slower          |
| Logs       |         4.23× |          7.21× (bzip2) | same size            | 1.66× slower          | **1.32× faster**      |
| Random     |      0.99998× | 1× (Brotli 5 · native) | same size            | 1.1× slower           | **2.2× faster**       |

- Smaller frames than any codec besides OpenZL on 6 of 8 inputs, and smaller than Zstandard 3 on 6.
- Encodes faster than Zstandard 3 on 2 of 8 inputs and slower on 6; decodes faster on 6 and slower on 1.

#### 2 · Compression ratio

Original size divided by complete frame size, headers and checksums included. **Bold** marks the smallest frame of each input. Values below 1× mean the frame is larger than the input.

| Codec                     | Timestamps |      Counters |     Codes |  Readings |   Records |  Weights |      Logs |   Random |
| :------------------------ | ---------: | ------------: | --------: | --------: | --------: | -------: | --------: | -------: |
| OpenZL auto               |         4× |     21845.33× |     3.72× |     9.13× |     2.77× |     1.2× |     4.23× | 0.99998× |
| OpenZL auto · level 1     |         4× |     21845.33× |     3.72× |     9.11× |     2.72× |     1.2× |     4.29× | 0.99998× |
| OpenZL auto · level 9     |         4× |     21845.33× |     3.56× | **9.13×** |     2.85× |     1.2× |     4.95× | 0.99998× |
| OpenZL auto · level 19    |         4× |     21845.33× |     3.66× |      9.1× |        3× |     1.2× |     5.96× | 0.99998× |
| OpenZL auto · no checksum |     **4×** | **26886.56×** | **3.72×** |     9.13× |     2.77× | **1.2×** |     4.23× | 0.99999× |
| OpenZL store              |   0.99998× |      0.99998× |  0.99998× |  0.99998× |  0.99998× | 0.99998× |  0.99998× | 0.99998× |
| OpenZL bitpack            |   0.99997× |      0.99997× |  0.99997× |  0.99997× |  0.99997× | 0.99997× |     1.14× | 0.99997× |
| OpenZL delta32            |   0.99996× |        15.99× |     1.07× |        2× |  0.99996× | 0.99996× |  0.99996× | 0.99996× |
| OpenZL transpose          |      3.45× |       122.93× |      1.2× |     2.94× |     4.51× |     1.2× |     4.23× | 0.99997× |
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
| OpenZL auto               |    262,197 |        48 |   281,626 |   114,855 |   378,299 |   875,375 |   247,948 | 1,048,600 |
| OpenZL auto · level 1     |    262,197 |        48 |   281,626 |   115,050 |   385,007 |   875,375 |   244,584 | 1,048,600 |
| OpenZL auto · level 9     |    262,197 |        48 |   294,774 |   114,798 |   368,222 |   875,375 |   211,844 | 1,048,600 |
| OpenZL auto · level 19    |    262,197 |        48 |   286,614 |   115,174 |   349,087 |   875,375 |   175,853 | 1,048,600 |
| OpenZL auto · no checksum |    262,188 |        39 |   281,617 |   114,846 |   378,290 |   875,366 |   247,939 | 1,048,591 |
| OpenZL store              |  1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 |
| OpenZL bitpack            |  1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 |   917,536 | 1,048,608 |
| OpenZL delta32            |  1,048,613 |    65,578 |   983,078 |   524,327 | 1,048,613 | 1,048,613 | 1,048,613 | 1,048,613 |
| OpenZL transpose          |    304,316 |     8,530 |   870,432 |   356,950 |   232,606 |   875,375 |   247,956 | 1,048,612 |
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
| OpenZL auto               |      128.1 |     1344.1 |       52.0 |       41.1 |       35.6 |      109.0 |       90.8 |      799.3 |
| OpenZL auto · level 1     |      130.7 |     1329.6 |       53.3 |       63.6 |       47.6 |      110.5 |      111.6 |      805.0 |
| OpenZL auto · level 9     |       98.2 |     1332.7 |       35.8 |       26.4 |       14.6 |       97.0 |       24.2 |      803.1 |
| OpenZL auto · level 19    |       46.7 |     1343.6 |       5.29 |       7.75 |       2.77 |       54.9 |       2.99 |      804.3 |
| OpenZL auto · no checksum |      130.4 |     1558.2 |       51.9 |       41.1 |       35.7 |      111.2 |       92.9 |      994.8 |
| OpenZL store              | **1657.5** | **1622.8** | **1658.9** | **1613.0** | **1632.5** | **1670.5** | **1636.1** | **1679.3** |
| OpenZL bitpack            |     1631.7 |     1615.4 |     1608.2 |     1582.0 |     1609.6 |     1624.7 |      345.1 |     1655.3 |
| OpenZL delta32            |     1233.2 |     1194.3 |      439.3 |      705.0 |     1200.4 |     1227.5 |     1207.9 |     1234.4 |
| OpenZL transpose          |      198.0 |      473.8 |       93.8 |       62.8 |       62.8 |      153.9 |       84.5 |      465.9 |
| OpenZL fields             |      122.6 |      914.9 |       50.7 |       40.7 |       56.2 |      104.0 |       84.7 |      364.4 |
| OpenZL lz4                |      165.5 |      917.3 |      288.5 |      271.9 |      147.6 |      804.5 |      258.3 |      812.2 |
| OpenZL zstd               |       84.3 |      263.9 |       71.2 |      128.2 |       70.4 |      227.8 |      153.6 |      640.3 |
| Zstandard 1               |      153.7 |      356.5 |      166.8 |      159.7 |      146.4 |      362.1 |      212.7 |     1318.0 |
| Zstandard 3               |       84.8 |      276.7 |       75.0 |      127.4 |       70.4 |      307.0 |      150.3 |      880.3 |
| Zstandard 19              |       4.08 |       3.80 |       3.45 |       3.45 |       3.69 |       6.63 |       2.88 |       7.52 |
| Brotli 5                  |       39.9 |       31.5 |       46.1 |       53.2 |       35.7 |       26.8 |       60.7 |       30.7 |
| LZ4                       |      135.8 |      959.0 |      987.3 |     1129.4 |      232.9 |     1024.3 |      186.9 |     1003.2 |
| zlib                      |       10.9 |       7.71 |       15.2 |       27.1 |       11.6 |       17.3 |       28.2 |       27.2 |
| bzip2                     |       6.71 |       5.87 |       11.3 |       14.3 |       7.07 |       5.53 |       11.5 |       4.99 |
| Zstandard 3 · native      |      190.3 |      551.4 |      144.8 |      235.8 |      150.3 |      648.5 |      279.0 |     1127.1 |
| Brotli 5 · native         |       36.6 |       26.9 |       36.2 |       52.6 |       31.0 |      136.4 |       56.5 |      256.1 |
| LZ4 · native              |      606.0 |     1169.7 |      572.5 |      549.1 |      602.3 |     1359.5 |      677.9 |     1244.9 |
| zlib · native             |       26.3 |       66.7 |       34.8 |       70.9 |       33.7 |       55.7 |       57.8 |       63.6 |

#### 4 · Decode speed (MiB/s)

Uncompressed MiB/s on one 1 MiB block. **Bold** marks the fastest pure-Dart codec of each input.

| Codec                     | Timestamps |   Counters |      Codes |   Readings |    Records |    Weights |       Logs |     Random |
| :------------------------ | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: |
| OpenZL auto               |     1021.2 |     1477.5 |      404.5 |      365.1 |      496.2 |      383.3 |      575.8 |     2305.3 |
| OpenZL auto · level 1     |     1028.9 |     1482.1 |      404.3 |      382.2 |      492.1 |      382.3 |      617.5 |     2292.3 |
| OpenZL auto · level 9     |     1027.7 |     1481.3 |      599.2 |      372.4 |      495.2 |      381.4 |      674.9 |     2270.9 |
| OpenZL auto · level 19    |     1035.7 |     1475.0 |      630.7 |      385.5 |      437.2 |      383.0 |      773.4 |     2258.6 |
| OpenZL auto · no checksum |     1210.5 |     1763.7 |      424.0 |      385.8 |      532.9 |      417.1 |      626.2 | **4598.7** |
| OpenZL store              |     2208.7 |     2254.1 |     2250.5 |     2140.7 |     2304.0 | **2345.0** | **2314.2** |     2288.8 |
| OpenZL bitpack            | **2313.5** | **2340.9** | **2342.2** | **2246.2** | **2345.1** |     2321.5 |      510.0 |     2335.9 |
| OpenZL delta32            |      820.3 |      726.8 |      355.0 |      557.4 |      826.3 |      836.5 |      837.8 |      825.0 |
| OpenZL transpose          |      521.9 |      664.5 |      230.9 |      304.2 |      494.8 |      383.3 |      290.0 |      518.8 |
| OpenZL fields             |     1027.3 |     1484.0 |      401.8 |      377.3 |      433.2 |      379.8 |      569.7 |     2309.0 |
| OpenZL lz4                |      146.5 |     1662.1 |      249.5 |      162.3 |      351.3 |     2325.3 |      457.5 |     2296.4 |
| OpenZL zstd               |      412.5 |      498.4 |      380.6 |      450.7 |      404.3 |      444.5 |      572.8 |     1524.3 |
| Zstandard 1               |      354.0 |      462.4 |      416.3 |      411.0 |      387.5 |      467.0 |      515.2 |     1406.2 |
| Zstandard 3               |      354.2 |      412.2 |      339.4 |      373.8 |      343.5 |      414.1 |      437.6 |     1072.1 |
| Zstandard 19              |      360.8 |      178.0 |      244.3 |      350.8 |      275.9 |      385.9 |      537.8 |     1093.6 |
| Brotli 5                  |      194.1 |      251.8 |      156.1 |      168.0 |      159.9 |      173.3 |      266.7 |     3999.6 |
| LZ4                       |       83.4 |     1158.0 |     1174.8 |     1168.8 |      226.8 |     1185.3 |      243.2 |     1145.4 |
| zlib                      |       95.7 |       64.3 |      142.7 |      192.0 |      113.5 |      122.2 |      269.3 |     2423.9 |
| bzip2                     |       13.8 |       21.4 |       25.6 |       32.0 |       16.3 |       10.9 |       32.0 |       10.9 |
| Zstandard 3 · native      |      410.5 |      776.2 |      470.4 |      516.6 |      543.5 |      658.0 |      589.8 |     1568.5 |
| Brotli 5 · native         |      470.5 |      368.5 |      333.2 |      467.1 |      281.7 |      191.1 |      605.6 |     1760.7 |
| LZ4 · native              |      767.5 |     1804.5 |     1498.3 |     1426.6 |     1446.0 |     1827.7 |     1519.0 |     1798.5 |
| zlib · native             |      448.1 |      382.3 |      550.6 |      687.5 |      455.5 |      351.2 |      727.5 |     1438.1 |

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
| 1 KiB | OpenZL auto          |  **27.36 µs** | **3.86 µs** | **37.64 µs** | **32.63 µs** |   **32.6 µs** |   **3.36 µs** | **28.03 µs** |   **3.36 µs** |
|       | Zstandard 3          |      585.1 µs |   586.13 µs |    592.24 µs |    586.64 µs |     589.96 µs |      564.3 µs |    564.08 µs |     544.21 µs |
|       | Zstandard 3 · native |     162.83 µs |   166.89 µs |    168.59 µs |    171.06 µs |     175.98 µs |     177.24 µs |    169.62 µs |     163.05 µs |
| 32 B  | OpenZL auto          | **810.96 ns** | **1.87 µs** |  **1.07 µs** |  **1.28 µs** | **786.77 ns** | **786.28 ns** |  **1.81 µs** | **809.35 ns** |
|       | Zstandard 3          |     542.56 µs |   536.98 µs |    539.99 µs |    539.38 µs |      537.9 µs |     537.07 µs |    535.42 µs |     545.62 µs |
|       | Zstandard 3 · native |     165.88 µs |   158.73 µs |    159.84 µs |    165.91 µs |      159.8 µs |     162.43 µs |    161.49 µs |     159.02 µs |

#### 7 · Small inputs: decode time

Time per call. **Bold** marks the fastest pure-Dart codec.

| Size  | Codec                |    Timestamps |     Counters |         Codes |      Readings |       Records |       Weights |          Logs |        Random |
| :---- | :------------------- | ------------: | -----------: | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: |
| 1 KiB | OpenZL auto          |   **1.82 µs** |  **1.52 µs** |   **2.65 µs** |   **9.46 µs** |   **9.16 µs** |   **1.02 µs** |    **6.6 µs** |   **1.03 µs** |
|       | Zstandard 3          |      42.89 µs |     44.59 µs |      35.11 µs |      45.43 µs |      45.13 µs |      44.58 µs |      43.12 µs |      35.88 µs |
|       | Zstandard 3 · native |      11.45 µs |     12.35 µs |       9.64 µs |      13.33 µs |      12.71 µs |      12.11 µs |      10.77 µs |       8.81 µs |
| 32 B  | OpenZL auto          | **246.23 ns** | **423.2 ns** | **245.18 ns** | **798.37 ns** | **246.12 ns** | **244.79 ns** | **245.71 ns** | **246.18 ns** |
|       | Zstandard 3          |      35.86 µs |     36.12 µs |       36.3 µs |      39.42 µs |      35.95 µs |      35.89 µs |      36.53 µs |      36.21 µs |
|       | Zstandard 3 · native |       8.66 µs |      9.49 µs |       8.66 µs |       8.87 µs |       8.57 µs |      8.66 µs† |       8.59 µs |      8.33 µs† |

**Inputs** · Each input comes from seed 421. Timestamps: 64-bit microsecond times about a second apart; Counters: consecutive 32-bit integers; Codes: 300 distinct 32-bit codes in random order; Readings: a float32 sensor walk in steps of 0.01; Records: 16-byte rows of an ID, a time, a kind, flags and a float32 value; Weights: normally distributed float32 weights; Logs: web server access log lines; Random: random bytes.

**Settings** · OpenZL writes checksums and compresses at level 3 unless a row says otherwise; `transpose` and `fields` get each input's record layout. Zstandard writes no checksum, and the other codecs use their defaults.

**Codecs** · Zstandard, zlib and bzip2 come from `archive`, Brotli from `brotli_fast` and LZ4 from `dart_lz4`, all in pure Dart. The native rows call C through `es_compression`, and zlib through `dart:io`.

- **archive** : https://pub.dev/packages/archive
- **brotli_fast** : https://pub.dev/packages/brotli_fast
- **dart_lz4** : https://pub.dev/packages/dart_lz4
- **es_compression** : https://pub.dev/packages/es_compression

† Batch variation exceeded 10%. Treat these timings as approximate.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT; peak memory 323 MiB
