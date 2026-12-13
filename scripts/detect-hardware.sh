#!/usr/bin/env bash
# Probe the box and emit tier settings on stdout as KEY=VALUE lines.
# up.sh captures these. Mirrors the tier table in BUILDING_BASILISK.md.
#
#   heavy : >=20 GB VRAM  -> qwen3.8:27b     (3090/4090, A100, 7900 XTX, M-32GB+)
#   light : >=10 GB VRAM  -> qwen3:8b        (3060 12GB, Arc A770, M-16GB)
#   cpu   : no usable GPU -> qwen3:4b        (slow but runs anywhere)
set -euo pipefail

vram_mib=0
has_nvidia=0
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
  has_nvidia=1
  # largest single GPU's total memory
  vram_mib=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null \
             | sort -n | tail -1 | tr -dc '0-9')
  vram_mib=${vram_mib:-0}
fi

if   [ "$vram_mib" -ge 20000 ]; then tier=heavy; model="qwen3.8:27b"
elif [ "$vram_mib" -ge 10000 ]; then tier=light; model="qwen3:8b"
else                                 tier=cpu;   model="qwen3:4b"
fi

ram_gb=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo 2>/dev/null || echo 0)

echo "WORKBENCH_TIER=$tier"
echo "BASILISK_MODEL=$model"
echo "ARTEX_LLM_MODEL=$model"
echo "HAS_NVIDIA=$has_nvidia"
echo "DETECTED_VRAM_MIB=$vram_mib"
echo "DETECTED_RAM_GB=$ram_gb"
