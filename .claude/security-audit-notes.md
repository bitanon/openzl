# Decoder review scope

Review the public byte-list and stream paths with attacker-controlled
frame bytes. Trace allocation sizes through frame, block, private header
and transform parsing. Check cumulative limits across blocks and the
nested Zstandard output limit. Account for intermediate expansion, empty
blocks, arithmetic overflow and JavaScript integer precision.

The chunked converter buffers encoded input until close. The output limit
does not cap this input buffer. XXH3 detects accidental corruption and
provides no authenticity guarantee. Keep the optional C fixture helper
outside the runtime dependency path.
