#!/bin/sh
# Compile every game's revision of AtariG1.qpf, one after the other.
# Run with Quartus's bin folder on the PATH. Bitstreams:
#   output_files/AtariG1_Hydra.rbf, output_files/AtariG1_PitFight.rbf
cd "$(dirname "$0")" || exit 1
for r in AtariG1_Hydra AtariG1_PitFight; do
    echo "==== $r ===="
    quartus_sh --flow compile AtariG1 -c "$r" || exit 1
done
echo "All revisions compiled."
