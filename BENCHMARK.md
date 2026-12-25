Each table measures 8 inputs of 1 MiB, from timestamps to random bytes. Speeds are **uncompressed MiB/s** in both directions, and every codec restores the original bytes before timing starts. The native rows call C libraries through FFI, for reference.

#### 1 · At a glance

OpenZL `auto` on each input, against the best ratio of the codecs besides OpenZL and against Zstandard 3, the pure-Dart Zstandard that OpenZL runs on its streams. **Bold** marks a win for OpenZL.

| Input      |  OpenZL ratio |       Best other ratio | Frame vs Zstandard 3 | Encode vs Zstandard 3 | Decode vs Zstandard 3 |
| :--------- | ------------: | ---------------------: | :------------------- | :-------------------- | :-------------------- |
| Timestamps |        **4×** |   2.54× (Zstandard 19) | **1.58× smaller**    | **1.42× faster**      | **2.8× faster**       |
| Counters   | **21845.33×** |          9.76× (bzip2) | **14442× smaller**   | **4.6× faster**       | **3.5× faster**       |
| Codes      |     **3.72×** |          3.66× (bzip2) | **1.96× smaller**    | 1.54× slower          | **1.27× faster**      |
| Readings   |     **9.13×** |          7.34× (bzip2) | **2.5× smaller**     | 3.2× slower           | about the same        |
| Records    |     **5.04×** |   2.43× (Zstandard 19) | **2.6× smaller**     | 1.56× slower          | **1.11× faster**      |
| Weights    |      **1.2×** |    1.08× (Zstandard 1) | **1.11× smaller**    | 3.2× slower           | about the same        |
| Logs       |         4.23× |          7.21× (bzip2) | same size            | 1.56× slower          | **1.29× faster**      |
| Random     |      0.99998× | 1× (Brotli 5 · native) | same size            | 1.06× slower          | **2.3× faster**       |

- Smaller frames than any codec besides OpenZL on 6 of 8 inputs, and smaller than Zstandard 3 on 6.
- Encodes faster than Zstandard 3 on 2 of 8 inputs and slower on 6; decodes faster on 6 and slower on 0.

#### 2 · Compression ratio

Original size divided by complete frame size, headers and checksums included. **Bold** marks the smallest frame of each input. Values below 1× mean the frame is larger than the input.

| Codec                     | Timestamps |      Counters |     Codes |  Readings |   Records |  Weights |      Logs |   Random |
| :------------------------ | ---------: | ------------: | --------: | --------: | --------: | -------: | --------: | -------: |
| OpenZL auto               |         4× |     21845.33× |     3.72× |     9.13× |     5.04× |     1.2× |     4.23× | 0.99998× |
| OpenZL auto · level 1     |         4× |     21845.33× |     3.72× |     9.11× |     5.03× |     1.2× |     4.29× | 0.99998× |
| OpenZL auto · level 9     |         4× |     21845.33× |     3.72× |     9.13× |     5.04× |     1.2× |     4.95× | 0.99998× |
| OpenZL auto · level 19    |         4× |     21845.33× |     3.72× | **9.13×** |     4.99× |     1.2× |     5.96× | 0.99998× |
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
| OpenZL auto · level 9     |    262,197 |        48 |   281,626 |   114,798 |   208,027 |   875,375 |   211,844 | 1,048,600 |
| OpenZL auto · level 19    |    262,197 |        48 |   281,626 |   114,794 |   210,216 |   875,375 |   175,853 | 1,048,600 |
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
| OpenZL auto               |      111.1 |     1145.1 |       47.9 |       38.2 |       43.5 |       92.5 |       88.3 |      694.5 |
| OpenZL auto · level 1     |      113.4 |     1101.2 |       49.5 |       58.5 |       45.6 |       95.2 |      106.4 |      678.2 |
| OpenZL auto · level 9     |       87.9 |     1135.6 |       28.0 |       24.7 |       22.6 |       84.2 |       22.3 |      685.9 |
| OpenZL auto · level 19    |       43.4 |     1131.3 |       4.58 |       4.57 |       6.15 |       48.9 |       2.76 |      678.8 |
| OpenZL auto · no checksum |      113.4 |     1305.6 |       48.7 |       38.6 |       43.6 |       94.8 |       88.7 |      814.0 |
| OpenZL store              | **1402.6** | **1498.7** | **1537.8** |     1485.8 | **1484.1** | **1503.1** | **1514.4** | **1515.0** |
| OpenZL bitpack            |     1355.9 |     1473.0 |     1493.9 | **1496.5** |     1412.1 |     1445.3 |      328.0 |     1483.0 |
| OpenZL delta32            |      977.7 |     1132.2 |      432.8 |      655.9 |     1021.8 |     1056.5 |     1053.9 |    1077.8† |
| OpenZL transpose          |      127.2 |      443.5 |       85.7 |       53.7 |       54.1 |      133.9 |       81.1 |      418.0 |
| OpenZL fields             |      110.5 |      782.8 |       47.8 |       38.6 |       50.5 |       86.7 |       80.9 |      305.2 |
| OpenZL lz4                |      158.7 |      815.4 |      276.8 |      258.2 |      140.4 |      743.8 |      245.3 |      733.0 |
| OpenZL zstd               |       79.1 |      246.2 |       69.4 |      123.8 |       66.5 |      216.0 |      146.0 |      567.3 |
| Zstandard 1               |      139.3 |      331.5 |      156.5 |      156.1 |      142.5 |      352.7 |      201.9 |     1128.7 |
| Zstandard 3               |       78.3 |      247.5 |       73.6 |      121.2 |       67.7 |      292.1 |      138.1 |      734.9 |
| Zstandard 19              |       3.44 |       3.42 |       3.16 |       3.30 |       3.21 |       5.70 |       2.52 |      5.91† |
| Brotli 5                  |       35.3 |       29.5 |       44.5 |       51.4 |       33.6 |       25.6 |       55.6 |       29.5 |
| LZ4                       |      122.3 |      845.8 |      895.5 |     1017.7 |      217.6 |      884.8 |      177.8 |      866.9 |
| zlib                      |       10.6 |       7.91 |       15.0 |       26.5 |       11.2 |       16.4 |       26.9 |       25.9 |
| bzip2                     |       6.24 |       5.58 |       11.0 |       13.8 |       6.72 |       5.18 |       10.8 |       4.89 |
| Zstandard 3 · native      |      178.2 |      520.3 |      140.1 |      230.8 |      141.1 |      601.2 |      259.6 |     965.9† |
| Brotli 5 · native         |       34.4 |       25.7 |       35.0 |       51.5 |       28.8 |      128.2 |       51.0 |      237.9 |
| LZ4 · native              |      539.1 |     1020.7 |      548.6 |      534.4 |      575.7 |     1143.9 |      640.4 |     1113.4 |
| zlib · native             |       24.7 |       63.4 |       33.3 |       67.4 |       32.3 |       52.9 |       54.7 |       62.2 |

#### 4 · Decode speed (MiB/s)

Uncompressed MiB/s on one 1 MiB block. **Bold** marks the fastest pure-Dart codec of each input.

| Codec                     | Timestamps |   Counters |      Codes |   Readings |    Records |    Weights |       Logs |      Random |
| :------------------------ | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ----------: |
| OpenZL auto               |      896.6 |     1384.6 |      399.9 |      364.7 |      360.0 |      372.3 |      523.0 |      1979.7 |
| OpenZL auto · level 1     |      908.6 |     1379.8 |      397.4 |      388.3 |      362.6 |      369.8 |      559.9 |     1985.2† |
| OpenZL auto · level 9     |      891.8 |     1372.9 |      398.5 |      366.7 |      381.6 |      362.2 |      624.1 |      2008.4 |
| OpenZL auto · level 19    |      897.9 |     1412.7 |      397.0 |      370.5 |      341.1 |      368.4 |      734.6 |      2061.6 |
| OpenZL auto · no checksum |     1007.9 |     1657.4 |      424.1 |      386.9 |      381.9 |      396.3 |      590.3 | **4194.6†** |
| OpenZL store              |     1907.0 | **2136.4** |     2107.2 |     2097.8 |     2078.1 |     2081.5 | **2114.2** |      2032.9 |
| OpenZL bitpack            | **1982.3** |     2110.3 | **2209.5** | **2166.6** | **2084.0** |     2156.8 |      494.2 |      2057.6 |
| OpenZL delta32            |      690.5 |      666.2 |      333.0 |      529.8 |      789.9 |      760.5 |      775.5 |       739.2 |
| OpenZL transpose          |      346.1 |      652.0 |      222.3 |      225.4 |      481.6 |      362.7 |      289.0 |       552.5 |
| OpenZL fields             |      902.0 |     1360.2 |      396.5 |      368.5 |      414.1 |      375.3 |      532.8 |      2059.7 |
| OpenZL lz4                |      135.3 |     1581.2 |      240.4 |      154.3 |      339.5 | **2224.6** |      428.4 |     2014.6† |
| OpenZL zstd               |      371.3 |      473.5 |      361.2 |      403.9 |      390.7 |      421.9 |      526.7 |     1303.9† |
| Zstandard 1               |      316.1 |      429.9 |      385.2 |      388.6 |      365.5 |      435.9 |      486.4 |     1141.5† |
| Zstandard 3               |      319.1 |      393.3 |      315.8 |      362.8 |      324.7 |      390.4 |      406.9 |      866.5† |
| Zstandard 19              |      324.0 |      169.8 |      230.5 |      334.6 |      264.0 |      359.3 |      501.0 |      876.9† |
| Brotli 5                  |      183.6 |      241.7 |      151.9 |      164.8 |      156.4 |      166.8 |      250.4 |     3236.1† |
| LZ4                       |       78.0 |    1050.6† |    1030.5† |    1027.2† |      212.7 |    1050.6† |      229.0 |      937.7† |
| zlib                      |       89.7 |       61.4 |      135.4 |      183.2 |      109.4 |      117.1 |      258.9 |     1999.4† |
| bzip2                     |       12.9 |       20.5 |       24.9 |       30.7 |       15.6 |       10.4 |       30.8 |        9.99 |
| Zstandard 3 · native      |      390.1 |      732.6 |      448.4 |      500.0 |      510.3 |      597.7 |      562.1 |     1345.2† |
| Brotli 5 · native         |      439.2 |      350.5 |      304.6 |      448.7 |      270.4 |      184.7 |      578.9 |     1476.3† |
| LZ4 · native              |      694.8 |     1603.3 |    1317.1† |     1299.9 |     1303.5 |     1736.5 |     1389.4 |     1561.2† |
| zlib · native             |      425.6 |      369.7 |      509.0 |      671.2 |      441.2 |      340.8 |      694.4 |     1239.3† |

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

| Size  | Codec                |    Timestamps |    Counters |        Codes |     Readings |       Records |     Weights |        Logs |        Random |
| :---- | :------------------- | ------------: | ----------: | -----------: | -----------: | ------------: | ----------: | ----------: | ------------: |
| 1 KiB | OpenZL auto          |  **29.41 µs** | **3.92 µs** | **38.86 µs** | **35.44 µs** |  **35.71 µs** | **3.51 µs** | **30.8 µs** |   **3.51 µs** |
|       | Zstandard 3          |     596.42 µs |   595.46 µs |    614.23 µs |    619.46 µs |     623.14 µs |   591.64 µs |   584.24 µs |     579.12 µs |
|       | Zstandard 3 · native |     183.84 µs |    179.7 µs |    183.82 µs |    186.58 µs |     196.78 µs |   181.11 µs |   184.78 µs |     177.61 µs |
| 32 B  | OpenZL auto          | **853.97 ns** |    **2 µs** |  **1.32 µs** |  **1.36 µs** | **834.51 ns** |  **833 ns** | **1.94 µs** | **847.89 ns** |
|       | Zstandard 3          |      547.6 µs |   564.51 µs |    624.95 µs |    570.71 µs |     566.47 µs |   563.87 µs |   568.02 µs |     565.71 µs |
|       | Zstandard 3 · native |     177.64 µs |   179.37 µs |    189.59 µs |    182.59 µs |     175.22 µs |   173.21 µs |   178.91 µs |     181.91 µs |

#### 7 · Small inputs: decode time

Time per call. **Bold** marks the fastest pure-Dart codec.

| Size  | Codec                |    Timestamps |      Counters |         Codes |      Readings |       Records |       Weights |          Logs |        Random |
| :---- | :------------------- | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: |
| 1 KiB | OpenZL auto          |   **1.82 µs** |   **1.53 µs** |   **2.87 µs** |  **10.34 µs** |   **9.96 µs** |   **1.04 µs** |   **6.92 µs** |   **1.04 µs** |
|       | Zstandard 3          |      44.34 µs |      46.23 µs |     37.77 µs† |     49.59 µs† |      49.71 µs |      46.92 µs |      45.46 µs |      37.09 µs |
|       | Zstandard 3 · native |      12.27 µs |      13.11 µs |      10.91 µs |     14.88 µs† |      14.16 µs |      12.67 µs |      12.74 µs |      10.12 µs |
| 32 B  | OpenZL auto          | **244.42 ns** | **470.41 ns** | **254.27 ns** | **822.72 ns** | **242.22 ns** | **242.05 ns** | **243.02 ns** | **271.32 ns** |
|       | Zstandard 3          |       37.5 µs |     41.99 µs† |     39.95 µs† |     41.45 µs† |      37.32 µs |      37.17 µs |      36.99 µs |      39.03 µs |
|       | Zstandard 3 · native |       9.21 µs |     10.73 µs† |     10.32 µs† |       9.75 µs |       9.36 µs |       9.47 µs |       9.85 µs |      10.24 µs |

**Inputs** · Each input comes from seed 421. Timestamps: 64-bit microsecond times about a second apart; Counters: consecutive 32-bit integers; Codes: 300 distinct 32-bit codes in random order; Readings: a float32 sensor walk in steps of 0.01; Records: 16-byte rows of an ID, a time, a kind, flags and a float32 value; Weights: normally distributed float32 weights; Logs: web server access log lines; Random: random bytes.

**Settings** · OpenZL writes checksums and compresses at level 3 unless a row says otherwise; `transpose` and `fields` get each input's record layout. Zstandard writes no checksum, and the other codecs use their defaults.

**Codecs** · Zstandard, zlib and bzip2 come from `archive`, Brotli from `brotli_fast` and LZ4 from `dart_lz4`, all in pure Dart. The native rows call C through `es_compression`, and zlib through `dart:io`.

- **archive** : https://pub.dev/packages/archive
- **brotli_fast** : https://pub.dev/packages/brotli_fast
- **dart_lz4** : https://pub.dev/packages/dart_lz4
- **es_compression** : https://pub.dev/packages/es_compression

† Batch variation exceeded 10%. Treat these timings as approximate.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.4 (stable) (Tue Dec 15 00:00:34 2026 -0800) on "windows_x64", AOT; peak memory 326 MiB
