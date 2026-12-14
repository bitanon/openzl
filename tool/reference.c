// Optional fixture generator for meta/openzl eff3d2c8db85. Never linked to Dart.
// Usage: echo 616263 | reference 0 28 3
#include <stdio.h>
#include <stdlib.h>
#include "openzl/zl_compress.h"
#include "openzl/zl_compressor.h"
#include "openzl/zl_decompress.h"

static int graph, version, flags;

static ZL_GraphID build(ZL_Compressor* c) {
    ZL_Compressor_setParameter(c, ZL_CParam_formatVersion, version);
    ZL_Compressor_setParameter(c, ZL_CParam_contentChecksum,
            (flags & 1) ? ZL_TernaryParam_enable : ZL_TernaryParam_disable);
    ZL_Compressor_setParameter(c, ZL_CParam_compressedChecksum,
            (flags & 2) ? ZL_TernaryParam_enable : ZL_TernaryParam_disable);
    ZL_Compressor_setParameter(c, ZL_CParam_storeOnExpansion, ZL_TernaryParam_disable);
    ZL_Compressor_setParameter(c, ZL_CParam_minStreamSize, 0);
    switch (graph) {
        case 0: return ZL_GRAPH_STORE;
        case 1: return ZL_GRAPH_CONSTANT;
        case 2: return ZL_GRAPH_BITPACK;
        case 3: return ZL_GRAPH_LZ4;
        case 4: return ZL_GRAPH_ZSTD;
        case 5: return ZL_Compressor_registerStaticGraph_fromPipelineNodes1o(c,
                ZL_NODELIST(ZL_NODE_INTERPRET_AS_LE32, ZL_NODE_DELTA_INT, ZL_NODE_ZIGZAG),
                ZL_GRAPH_BITPACK);
        case 6: return ZL_Compressor_registerStaticGraph_fromPipelineNodes1o(c,
                ZL_NODELIST(ZL_NODE_INTERPRET_AS_LE32, ZL_NODE_DELTA_INT),
                ZL_GRAPH_CONSTANT);
        default: return ZL_GRAPH_COMPRESS_GENERIC;
    }
}

static unsigned char input[1 << 24], output[1 << 25];

int main(int argc, char** argv) {
    if (argc != 4) return 2;
    graph = atoi(argv[1]);
    version = atoi(argv[2]);
    flags = atoi(argv[3]);
    size_t size = 0;
    unsigned byte;
    while (scanf("%2x", &byte) == 1) {
        if (size == sizeof(input)) return 2;
        input[size++] = (unsigned char)byte;
    }
    ZL_Report result = graph < 0
            ? ZL_decompress(output, sizeof(output), input, size)
            : ZL_compress_usingGraphFn(output, sizeof(output), input, size, build);
    if (ZL_isError(result)) {
        fprintf(stderr, "%s\n", ZL_ErrorCode_toString(ZL_errorCode(result)));
        return 1;
    }
    for (size_t i = 0; i < ZL_validResult(result); ++i) printf("%02x", output[i]);
    puts("");
    return 0;
}
