// Optional fixture generator for meta/openzl eff3d2c8db85. Never linked to Dart.
// Usage: echo 616263 | reference 0 28 3
#include <stdio.h>
#include <stdlib.h>
#include "openzl/zl_compress.h"
#include "openzl/zl_compressor.h"
#include "openzl/zl_decompress.h"
#include "openzl/codecs/zl_bitsplit.h"
#include "openzl/codecs/zl_conversion.h"
#include "openzl/codecs/zl_float_deconstruct.h"
#include "openzl/codecs/zl_lz.h"
#include "openzl/codecs/zl_merge_sorted.h"
#include "openzl/codecs/zl_partition.h"
#include "openzl/codecs/zl_split_by_struct.h"

static int graph, version, flags;

// Field LZ on records of `width` bytes, its five outputs stored.
static ZL_GraphID fieldLz(ZL_Compressor* c, int width) {
    ZL_GraphID const lz = ZL_Compressor_registerStaticGraph_fromNode(c,
            ZL_NODE_FIELD_LZ,
            ZL_GRAPHLIST(ZL_GRAPH_STORE, ZL_GRAPH_STORE, ZL_GRAPH_STORE,
                    ZL_GRAPH_STORE, ZL_GRAPH_STORE));
    ZL_RESULT_OF(ZL_NodeID) const node =
            ZL_Compressor_parameterizeConvertSerialToStructNode(c, width);
    if (ZL_RES_isError(node)) return ZL_GRAPH_ILLEGAL;
    return ZL_Compressor_registerStaticGraph_fromNode1o(c, ZL_RES_value(node), lz);
}

// `node`, with two outputs, both stored.
static ZL_GraphID stored2(ZL_Compressor* c, ZL_NodeID node) {
    return ZL_Compressor_registerStaticGraph_fromNode(c, node,
            ZL_GRAPHLIST(ZL_GRAPH_STORE, ZL_GRAPH_STORE));
}

// Records of `width` bytes, split into one stored stream per byte.
static ZL_GraphID split(ZL_Compressor* c, int width) {
    ZL_GraphID const columns = ZL_Compressor_registerStaticGraph_fromNode(c,
            ZL_NODE_TRANSPOSE_SPLIT, ZL_GRAPHLIST(ZL_GRAPH_STORE));
    ZL_RESULT_OF(ZL_NodeID) const node =
            ZL_Compressor_parameterizeConvertSerialToStructNode(c, width);
    if (ZL_RES_isError(node)) return ZL_GRAPH_ILLEGAL;
    return ZL_Compressor_registerStaticGraph_fromNode1o(c, ZL_RES_value(node), columns);
}

// Field LZ on records of `width` bytes: split literals, tokens as integers,
// quantized offsets and lengths, all stored.
static ZL_GraphID fieldLzCoded(ZL_Compressor* c, int width) {
    ZL_GraphID const literals = ZL_Compressor_registerStaticGraph_fromNode(c,
            ZL_NODE_TRANSPOSE_SPLIT, ZL_GRAPHLIST(ZL_GRAPH_STORE));
    ZL_GraphID const tokens = ZL_Compressor_registerStaticGraph_fromNode1o(c,
            ZL_NODE_INTERPRET_TOKEN_AS_LE, ZL_GRAPH_STORE);
    ZL_GraphID const offsets = stored2(c, ZL_NODE_QUANTIZE_OFFSETS);
    ZL_GraphID const lengths = stored2(c, ZL_NODE_QUANTIZE_LENGTHS);
    ZL_GraphID const lz = ZL_Compressor_registerStaticGraph_fromNode(c,
            ZL_NODE_FIELD_LZ,
            ZL_GRAPHLIST(literals, tokens, offsets, lengths, lengths));
    ZL_RESULT_OF(ZL_NodeID) const node =
            ZL_Compressor_parameterizeConvertSerialToStructNode(c, width);
    if (ZL_RES_isError(node)) return ZL_GRAPH_ILLEGAL;
    return ZL_Compressor_registerStaticGraph_fromNode1o(c, ZL_RES_value(node), lz);
}

// Records of width bytes into `graph`.
static ZL_GraphID records(ZL_Compressor* c, int width, ZL_GraphID graph) {
    ZL_RESULT_OF(ZL_NodeID) const node =
            ZL_Compressor_parameterizeConvertSerialToStructNode(c, width);
    if (ZL_RES_isError(node)) return ZL_GRAPH_ILLEGAL;
    return ZL_Compressor_registerStaticGraph_fromNode1o(c, ZL_RES_value(node), graph);
}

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
        case 8: case 9: case 10: case 11: return fieldLz(c, 1 << (graph - 8));
        case 12: return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                ZL_NODE_INTERPRET_AS_LE32, stored2(c, ZL_NODE_QUANTIZE_OFFSETS));
        case 13: return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                ZL_NODE_INTERPRET_AS_LE32, stored2(c, ZL_NODE_QUANTIZE_LENGTHS));
        case 14: return split(c, 4);
        case 15: case 16: case 17: return fieldLzCoded(c, 1 << (graph - 14));
        case 18: case 19: case 20:
            return records(c, 1 << (graph - 17), ZL_GRAPH_FIELD_LZ);
        case 21: return ZL_GRAPH_HUFFMAN;
        case 22: return ZL_GRAPH_FSE;
        case 23: return records(c, 2, ZL_GRAPH_HUFFMAN);
        case 24: {
            ZL_RESULT_OF(ZL_GraphID) const tokens = ZL_Compressor_buildTokenizeGraph(
                    c, ZL_Type_numeric, false, ZL_GRAPH_STORE, ZL_GRAPH_STORE);
            if (ZL_RES_isError(tokens)) return ZL_GRAPH_ILLEGAL;
            return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    ZL_NODE_INTERPRET_AS_LE16, ZL_RES_value(tokens));
        }
        case 25: case 26: case 27: {
            // Two segments, the first of two elements: records of 4 bytes,
            // 32-bit integers or bytes.
            static const size_t sizes[] = { 2, 0 };
            ZL_Type const type = graph == 25 ? ZL_Type_struct
                    : graph == 26 ? ZL_Type_numeric : ZL_Type_serial;
            ZL_GraphID const stores[] = { ZL_GRAPH_STORE, ZL_GRAPH_STORE };
            ZL_GraphID const parts =
                    ZL_Compressor_registerSplitGraph(c, type, sizes, stores, 2);
            if (graph == 27) return parts;
            if (graph == 26) return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    ZL_NODE_INTERPRET_AS_LE32, parts);
            return records(c, 4, parts);
        }
        case 28: case 29: case 30: {
            // The numeric transformer graph on 16, 32 or 64-bit integers.
            ZL_NodeID const nodes[] = { ZL_NODE_INTERPRET_AS_LE16,
                    ZL_NODE_INTERPRET_AS_LE32, ZL_NODE_INTERPRET_AS_LE64 };
            return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    nodes[graph - 28], ZL_GRAPH_TRANSFORMER_NUMERIC);
        }
        case 31: return ZL_GRAPH_HUFFMAN_PIVCO;
        case 32: case 33:
            // Partitioned 16 or 32-bit integers; the graph takes no others.
            return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    graph == 32 ? ZL_NODE_INTERPRET_AS_LE16
                                : ZL_NODE_INTERPRET_AS_LE32,
                    ZL_GRAPH_PARTITION_BITPACK);
        case 34: return ZL_GRAPH_LZ;
        case 35: case 36: {
            // Records of 4 bytes split by fields of 1, 2 and 1 bytes, or
            // one field of 4.
            static const size_t three[] = { 1, 2, 1 }, one[] = { 4 };
            ZL_GraphID const stores[] = { ZL_GRAPH_STORE, ZL_GRAPH_STORE,
                    ZL_GRAPH_STORE };
            return graph == 35
                    ? ZL_Compressor_registerSplitByStructGraph(c, three, stores, 3)
                    : ZL_Compressor_registerSplitByStructGraph(c, one, stores, 1);
        }
        case 37: case 38: case 39:
            // Big-endian 16, 32 or 64-bit integers.
            return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    ZL_Node_convertSerialToNumBE(16 << (graph - 37)),
                    ZL_GRAPH_STORE);
        case 40: return records(c, 4,
                ZL_Compressor_registerStaticGraph_fromNode1o(c,
                        ZL_NODE_CONVERT_STRUCT_TO_NUM_BE, ZL_GRAPH_STORE));
        case 41: case 42: case 43: {
            // float32, bfloat16 or float16 split into signs and fractions
            // and exponents, both stored.
            ZL_NodeID const nodes[] = { ZL_NODE_INTERPRET_AS_LE32,
                    ZL_NODE_INTERPRET_AS_LE16, ZL_NODE_INTERPRET_AS_LE16 };
            ZL_NodeID const floats[] = { ZL_NODE_FLOAT32_DECONSTRUCT,
                    ZL_NODE_BFLOAT16_DECONSTRUCT, ZL_NODE_FLOAT16_DECONSTRUCT };
            return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    nodes[graph - 41], stored2(c, floats[graph - 41]));
        }
        case 44: case 45: case 46: case 47: case 48: case 49: case 50: {
            // Bit splits, all outputs stored: the top 8 bits, then IEEE
            // floats, on 16, 32 or 64-bit integers, then bfloat16.
            ZL_NodeID const nodes[] = { ZL_NODE_INTERPRET_AS_LE16,
                    ZL_NODE_INTERPRET_AS_LE32, ZL_NODE_INTERPRET_AS_LE64 };
            int const k = graph - 44;
            ZL_NodeID const split = k < 3 ? ZL_NODE_BITSPLIT_TOP8
                    : k < 6 ? ZL_NODE_BITSPLIT_FP : ZL_NODE_BITSPLIT_BF16;
            return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    nodes[k < 6 ? k % 3 : 0],
                    ZL_Compressor_registerStaticGraph_fromNode(c, split,
                            ZL_GRAPHLIST(ZL_GRAPH_STORE)));
        }
        case 51:
            // Sorted runs of 32-bit integers merged, both outputs stored.
            return ZL_Compressor_registerStaticGraph_fromNode1o(c,
                    ZL_NODE_INTERPRET_AS_LE32,
                    ZL_Compressor_registerMergeSortedGraph(c, ZL_GRAPH_STORE,
                            ZL_GRAPH_STORE, ZL_GRAPH_STORE));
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
