# Building Basilisk

A from-nothing build guide for Basilisk: a local, offline-capable AI assistant plus the static reverse-engineering toolchain it is meant to support.

This guide is written for someone starting with a bare Windows or Linux machine and no prior setup. It is modular on purpose. Two things are pluggable:

1. **The brain** (what answers your questions): a local model, the Claude API, or any other API backend. Pick one, swap later without rebuilding everything.
2. **The reverse-engineering acquisition path** (how you get the app to analyse): APK file only, physical phone, or Android Virtual Device. Each has trade-offs covered below.

> **Variables you fill in.** Anywhere you see `ALL_CAPS` in backticks, that is a value you supply. The most important one is `BASILISK_MODEL` (the exact model tag). Set these once at the top of your shell and reuse them.

```bash
# Put this in ~/.basilisk.env and `source` it
export BASILISK_HOME="$HOME/basilisk"
export BASILISK_MODEL="qwen3.8:27b"     # reference base tag; see Part B1 to verify on the box
export RE_HOME="$HOME/re"               # reverse-engineering workspace
export RE_VENV="$HOME/re-venv"          # python venv for RE tooling
```

---

## 0. What Basilisk is

Basilisk is a thin, self-contained assistant:

```
  you ──> web UI (HTML) ──> python server ──> [ BRAIN ]
                                 │                 ├─ local model (Ollama)   ← default
                                 │                 ├─ Claude API
                                 │                 └─ other API
                                 └─ RAG seam ──> your own write-ups / runbooks
```

The point of running it locally is privacy and the ability to work offline on sensitive material. The point of the swappable brain is that the same UI and RAG layer works whether the answer comes from a model on your own GPU or from a cloud API.

The reverse-engineering toolchain (Part E) is separate software, but it is bundled here because Basilisk exists partly to assist that work, and a colleague reproducing your setup needs both.

---

## 1. Decisions to make up front

### 1a. Pick a brain

| Option | VRAM / hardware | Cost | Offline | Privacy | Capability | Best when |
|---|---|---|---|---|---|---|
| **Local model (Ollama)** | GPU with 16GB+ VRAM for a useful model | free after hardware | yes | full, nothing leaves the box | good, below frontier | sensitive data, air-gapped work, no per-token cost |
| **Claude API** | almost none (any laptop) | per-token | no | data goes to the provider | frontier | best quality, no GPU, non-sensitive work |
| **Other API (OpenAI, local vLLM endpoint, etc.)** | depends | varies | depends | depends | varies | you already have an endpoint |

**Recommendation:** build the local path as the default (it is the whole reason Basilisk exists), but wire the server so the brain is one config line. Then you can point it at Claude when you want frontier quality on non-sensitive questions, and back at the local model for anything you cannot send off-box. Part C shows the adapter pattern that makes this one setting.

### 1b. Pick how you get apps to reverse (RE acquisition path)

This only matters for the RE side (Part E). All three feed the same **static** analysis. You are analysing the app's compiled code on disk, not necessarily running it.

| Path | What you need | Pros | Cons |
|---|---|---|---|
| **APK file only** | just the `.apk` (or split APKs) | zero hardware, fully scriptable, works in WSL2 with no USB hassle, isolates cleanly | you have to source the APK; no way to confirm dynamic behaviour |
| **Physical phone** | an Android device + USB | real APK exactly as shipped, no emulator detection, can confirm BLE/hardware behaviour against a real unit | needs hardware; USB passthrough into WSL2 is fiddly (see Part E); many phones are locked/unrootable so unrooted-only workflow |
| **Android Virtual Device (AVD)** | Android Studio / cmdline-tools | no hardware, snapshots, scriptable, can run the app for dynamic confirmation | many commercial apps detect and refuse emulators; ARM-native `.so` libs run slowly or not at all on x86 AVDs; Play Store install of protected apps is painful; nested virtualisation inside WSL2 is a nightmare |

**Recommendation for this setup:** default to **APK-file-only static analysis**. It is the lowest-friction path, it works entirely inside WSL2, and the bulk of the real findings (hardcoded keys, endpoints, BLE command structure, crypto) come out of static analysis. Keep a **physical phone** as the acquisition method of choice when you need the exact shipped APK or need to confirm hardware/BLE behaviour against a unit you own. Reach for an **AVD** only for optional dynamic confirmation, and expect emulator detection to get in the way.

> **Scope note (read this).** The RE workflow here is for **sanctioned, static analysis for vendor disclosure**: analysis authorised by your lab manager, static only, findings go to the vendor rather than being published, and any hardware testing is done on units you own. Keep inside that scope. The tooling is neutral; how you use it is not.

### 1c. Pick an OS environment

| Environment | LLM inference | RE static | RE with device (adb/USB) | Notes |
|---|---|---|---|---|
| **Native Linux** | best (NVIDIA or AMD) | best | best (clean USB/adb) | ideal on a Linux-only box; best for AMD and for any later GPU training |
| **macOS (native)** | excellent on Apple Silicon (Metal/MLX) | excellent | good (adb works natively over USB) | no WSL, no VM; unified memory runs the 27B on a 32GB+ Mac |
| **WSL2 (Ubuntu 24.04) on Windows** | excellent on NVIDIA (GPU via Windows driver); **AMD limited** | excellent | awkward (USB needs `usbipd-win`) | the pragmatic choice on a Windows gaming box with an NVIDIA card |
| **Windows native** | good (NVIDIA CUDA, AMD via Vulkan) | workable (tools exist, paths differ) | good (native adb, no passthrough) | fine if you dislike WSL; RE tooling is less turnkey than on Linux/mac |
| **VM (VirtualBox/VMware)** | poor (GPU passthrough hard) | fine but slow | fine (USB passthrough is easy in a VM) | good for isolating RE, bad for the local model |

**Recommendation by platform:**

- **Windows + NVIDIA:** WSL2 Ubuntu 24.04. GPU inference works through the Windows driver with no in-guest driver install; static RE is happy there. Do the one device step (pulling an APK off a phone) on the Windows host or over `usbipd-win`, or just copy the `.apk` in.
- **Windows + AMD:** native Windows with the Vulkan backend, or dual-boot Linux for ROCm. AMD under WSL2 is limited.
- **Linux (any GPU):** native, strictly best, especially for AMD and for device work.
- **Mac (Apple Silicon):** native macOS. Install Ollama and Metal just works; no WSL, no VM.

The command blocks below are written for **Ubuntu/Debian (apt)**, which covers WSL2 and native Linux. Part 3 has compact host-setup branches for Linux-native and macOS; Part E notes the macOS (`brew`) tool equivalents. Where a step is Windows/WSL-specific it says so.

---

## 2. Hardware requirements

### It is not NVIDIA-only

Ollama runs on four accelerator backends. You do not need an NVIDIA card. If you have no capable GPU at all, use the Claude-API brain (1a) and skip this entirely.

| Accelerator | Platform | Backend | Notes |
|---|---|---|---|
| **NVIDIA** (compute 5.0+, driver 531+) | Windows, Linux, WSL2 | CUDA | first-class, auto-detected |
| **AMD RDNA3+** (RX 7000, gfx1100/1101/1102) | Linux (best), Windows | ROCm v7 / HIP7 (Windows stack ships with AMD Adrenalin) | Linux auto-detects; **AMD under WSL2 is limited**, prefer native Linux or Vulkan on Windows |
| **AMD older / iGPU, Intel Arc, other** | Linux, Windows | **Vulkan** (experimental) | broadest coverage incl. integrated GPUs; lower perf than CUDA/ROCm |
| **Apple Silicon** (M1–M4) | macOS native | Metal; MLX via the `qwen3.8:27b-mlx` tag | **no WSL**; unified memory is the VRAM; a 27B Q4 wants 32GB+ |
| **Any CPU** | all | CPU | works, slow; needs RAM ≥ model size |

Ollama auto-detects whatever is present. The install command is the same everywhere; only the driver/runtime prerequisite differs per vendor (Part B1).

### Memory the local model needs (vendor-neutral)

Size by the model, not the card. "VRAM" below means dedicated GPU memory on NVIDIA/AMD/Intel, or **unified memory** on Apple Silicon.

| Tier | Memory for the model | What runs | Example hardware |
|---|---|---|---|
| Minimum useful | ~6GB | 8B dense at Q4 | RTX 3060 12GB, RX 7600, M1/M2 16GB, Intel Arc A770 |
| Comfortable | ~18–20GB | the reference **`qwen3.8:27b`** at Q4_K_M, or a 30B-class MoE | RTX 3090/4090 24GB, RX 7900 XTX 24GB, M-series 32GB+ |
| Reference (this build) | ~18GB used of 24GB | `qwen3.8:27b` Q4_K_M, ~60 tok/s | **RTX 3090 Ti 24GB** |

- **System RAM:** 32GB recommended. On Apple Silicon the unified memory *is* both system and GPU memory, so size up (36GB+ to run the 27B comfortably alongside the OS).
- **Disk:** 50GB+ free. Model weights are 5 to 20GB each; RE work and extracted libs add up.
- **CPU:** anything modern. Inference is accelerator-bound; RE decompilation is CPU-bound and benefits from more cores.

### For a Claude-API or other-API brain

Almost nothing. Any laptop runs the UI and server. A GPU is irrelevant. This is the right choice if you have no capable GPU.

### For the RE toolchain (independent of brain)

- 8GB+ RAM, 4+ cores. Decompiling (jadx, Ghidra) and building blutter are the heavy steps.
- 20GB+ free disk for SDKs, the dart SDK blutter pulls, and per-target output.

---

## 3. Base system setup

Pick the host path that matches your platform, then continue to Part B:

- **Windows + NVIDIA:** 3a → 3b → 3c → 3d (WSL2 Ubuntu).
- **Native Linux:** 3e, then 3c and 3d.
- **macOS (Apple Silicon):** 3f.

### 3a. Install WSL2 and Ubuntu (Windows + NVIDIA host)

In an **admin PowerShell**:

```powershell
wsl --install -d Ubuntu-24.04
# reboot if prompted, then set a UNIX username/password when Ubuntu first launches
wsl --set-default-version 2
wsl -l -v          # confirm your distro shows VERSION 2
```

### 3b. GPU in WSL2 (local-model brain only)

You do **not** install a Linux GPU driver inside WSL. The GPU is exposed through the Windows driver.

1. On Windows, install the current **NVIDIA Game Ready or Studio driver**. That driver includes WSL CUDA support.
2. Inside Ubuntu, confirm the GPU is visible:

```bash
nvidia-smi        # should list your 3090 Ti and a driver/CUDA version
```

If `nvidia-smi` is missing, your Windows driver is too old or WSL needs a restart (`wsl --shutdown` from PowerShell, then reopen Ubuntu).

> You only need the full **CUDA toolkit** inside WSL if you later do LoRA/fine-tuning (compiling against CUDA, PyTorch with GPU). For Ollama inference and RAG, the Windows driver is enough. Ollama ships its own CUDA runtime.

### 3c. Base packages

```bash
sudo apt update && sudo apt -y upgrade
sudo apt -y install \
  build-essential git curl wget unzip \
  python3 python3-venv python3-pip pipx \
  openssl imagemagick jq
```

### 3d. Create the Basilisk home and env file

```bash
mkdir -p "$HOME/basilisk"
cat > "$HOME/.basilisk.env" <<'EOF'
export BASILISK_HOME="$HOME/basilisk"
export BASILISK_MODEL="qwen3.8:27b"
export BASILISK_BACKEND="ollama"       # ollama | anthropic | openai
export RE_HOME="$HOME/re"
export RE_VENV="$HOME/re-venv"
EOF
echo 'source ~/.basilisk.env' >> ~/.bashrc
source ~/.basilisk.env
```

### 3e. Alternative: native Linux host

No WSL step. Install the GPU runtime for your vendor, then do 3c and 3d as written.

```bash
# NVIDIA: install the proprietary driver for your distro, then confirm
nvidia-smi

# AMD (ROCm): install ROCm v7 and add yourself to the render/video groups
sudo amdgpu-install --usecase=rocm
sudo usermod -aG render,video "$USER"   # log out/in after
rocminfo | grep gfx                     # confirm your gfx target is listed

# No supported CUDA/ROCm card? Ollama's Vulkan backend may still use the GPU.
```

Ollama auto-detects NVIDIA, AMD (ROCm), or Vulkan at `ollama serve` time. Then continue at **3c** (packages) and **3d** (env file).

### 3f. Alternative: macOS (Apple Silicon)

No WSL, no VM, no GPU driver. Metal acceleration is automatic.

```bash
# install Homebrew if you don't have it, then:
brew install ollama git python openssl imagemagick jq
brew install --cask temurin          # JDK for jadx/Ghidra (Part E)
ollama serve &                        # Metal is used automatically

# on Apple Silicon, use the MLX-compiled model tag (set it in your env file):
#   export BASILISK_MODEL="qwen3.8:27b-mlx"
```

Create the env file as in 3d, but note the model lives in unified memory, so leave headroom for macOS (a 27B Q4 wants a 32GB+ Mac). Then continue to Part B.

---

## Part B. The brain

Build whichever you chose in 1a. You can set up more than one and switch with `BASILISK_BACKEND`.

### B0. Python virtualenv (do this before any `pip install`)

The server and the Claude/other-API brains need Python packages, and Ubuntu 24.04 refuses system-wide `pip` (PEP 668). Create the venv once, now, so B2 and Part C install into it:

```bash
python3 -m venv "$BASILISK_HOME/venv"
source "$BASILISK_HOME/venv/bin/activate"
```

Re-activate it (`source "$BASILISK_HOME/venv/bin/activate"`) in any shell where you run `pip` or the server.

### B1. Local model via Ollama (default)

**Install Ollama** (Linux / WSL2; macOS users already did this via `brew` in 3f). `qwen3.8:27b` needs **Ollama v0.32.12 or newer** (the release that added the model), so check the version and update if older:

```bash
curl -fsSL https://ollama.com/install.sh | sh
ollama --version        # must be >= 0.32.12
```

The same binary covers NVIDIA (CUDA), AMD (ROCm), Vulkan, and Apple Metal; it picks the backend from what it finds.

**Start the service, but mind the systemd conflict.** On Linux/WSL2 *with systemd*, the install script already registers and starts a service bound to `127.0.0.1:11434`. Running `ollama serve` by hand then fails with "address already in use". Check first:

```bash
systemctl status ollama      # if active, it's already running: skip the manual start
# only if NO service is running (e.g. WSL2 without systemd enabled):
ollama serve &>/tmp/ollama.log &
```

Confirm it sees your accelerator:

```bash
# systemd service: journalctl -u ollama --no-pager | grep -iE "cuda|rocm|vulkan|metal|inference compute"
# manual start:    grep -iE "cuda|rocm|vulkan|metal|inference compute" /tmp/ollama.log
# NVIDIA: nvidia-smi   |   AMD: rocminfo | grep gfx   |   Apple: Metal is implicit
```

If no accelerator is found it falls back to CPU (slow but functional). On an unsupported AMD/Intel GPU, Ollama's Vulkan backend may still pick it up.

**Get the exact model (this is the "same model as me" step):**

The reference build runs **`qwen3.8:27b`** (stock, not abliterated), tuned via a Modelfile and wrapped as a custom model named **`basilisk:latest`**. It runs at Q4_K_M, 32k context, ~60 tok/s fully on a 3090 Ti. An abliterated variant (`huihui_ai/qwen3.8-abliterated`) was tested and dropped because the stock model does not refuse legitimate offensive/RE work, so abliteration added nothing.

Pull the base tag and record it. On **Apple Silicon** use the MLX-compiled tag `qwen3.8:27b-mlx` instead (same 18GB, built for Metal):

```bash
export BASILISK_MODEL="qwen3.8:27b"          # Apple Silicon: qwen3.8:27b-mlx
sed -i "s|^export BASILISK_MODEL=.*|export BASILISK_MODEL=\"$BASILISK_MODEL\"|" ~/.basilisk.env
ollama pull "$BASILISK_MODEL"
```

The default build is Q4_K_M, 18GB (17GB weights + a 931MB vision encoder), 262K context, with vision/tools/thinking enabled. `qwen3.8:latest` and `qwen3.8` both alias to this.

To confirm you are matching the reference machine exactly, run this **on that machine** and compare the base tag:

```bash
ollama list                                   # shows basilisk:latest and the base
ollama show basilisk --modelfile | head -1    # the FROM line = the real base tag
```

**Confirm it fits and check speed:**

```bash
ollama run "$BASILISK_MODEL" "say hello in one word"
ollama ps        # STATUS should show 100% GPU; any CPU split kills the token rate
```

The default is *already* the Q4_K_M build, so there is no smaller standard quant to "drop to" without changing model. If `ollama ps` shows a CPU split on a 24GB card, context is the usual cause, not the weights. **Fix order: lower `num_ctx` in the Modelfile (below) first;** only if it still spills, move to a smaller base model (an 8B). Going the other way (`qwen3.8:27b-q8_0`) is 30GB, larger, not smaller.

**Tune behaviour with a Modelfile** (this is where "Basilisk" the persona/config lives, separate from the raw base model):

```bash
cat > "$BASILISK_HOME/Modelfile" <<EOF
FROM $BASILISK_MODEL

# deterministic-ish, room for technical reasoning over big RE dumps
PARAMETER temperature 0.4
PARAMETER num_ctx 32768
PARAMETER repeat_penalty 1.1

SYSTEM """You are Basilisk, a direct, technical local assistant for security,
GRC, and reverse-engineering work. No fluff. Give real answers and challenge
bad assumptions. Step by step for technical tasks."""
EOF

ollama create basilisk -f "$BASILISK_HOME/Modelfile"
ollama run basilisk "what are you?"
```

From here the server talks to the model named `basilisk` (your tuned wrapper), not the raw base tag.

### B2. Claude API brain

1. Get an API key from the Claude Console.
2. Store it (do not commit it):

```bash
echo 'export ANTHROPIC_API_KEY="REPLACE_ME"' >> ~/.basilisk.env
source ~/.basilisk.env
source "$BASILISK_HOME/venv/bin/activate"   # the venv from B0
pip install anthropic
```

That is the entire setup. No GPU, no model download. Switch to it with `export BASILISK_BACKEND="anthropic"`.

### B3. Other API brain

Any OpenAI-compatible endpoint (a hosted provider, or a local vLLM/llama.cpp server) works through the same adapter. Set `BASILISK_BACKEND="openai"` and point a base-URL env var at the endpoint. The adapter stub is in Part C.

---

## Part C. Web UI and the brain-swap

The server is a small Python app that serves the HTML UI and forwards chat to whichever backend `BASILISK_BACKEND` names. This is what makes the brain swappable in one line.

### C1. Python packages

The venv already exists (B0). Activate it and add the server deps:

```bash
source "$BASILISK_HOME/venv/bin/activate"
pip install flask requests anthropic
```

### C2. The backend adapter (reference pattern)

Create `$BASILISK_HOME/server.py`. The key idea is one function per backend and a dispatcher that reads `BASILISK_BACKEND`:

```python
import os, requests
from flask import Flask, request, jsonify, send_from_directory

app = Flask(__name__, static_folder="web")
BACKEND = os.environ.get("BASILISK_BACKEND", "ollama")
MODEL   = os.environ.get("BASILISK_MODEL", "basilisk")

def ask_ollama(prompt):
    r = requests.post("http://127.0.0.1:11434/api/generate",
                      json={"model": "basilisk", "prompt": prompt, "stream": False})
    return r.json()["response"]

def ask_anthropic(prompt):
    import anthropic
    c = anthropic.Anthropic()  # reads ANTHROPIC_API_KEY
    m = c.messages.create(model="claude-opus-4-8", max_tokens=1024,
                          messages=[{"role": "user", "content": prompt}])
    return m.content[0].text

def ask_openai(prompt):
    base = os.environ.get("OPENAI_BASE_URL", "http://127.0.0.1:8000/v1")
    key  = os.environ.get("OPENAI_API_KEY", "none")
    r = requests.post(f"{base}/chat/completions",
                      headers={"Authorization": f"Bearer {key}"},
                      json={"model": MODEL,
                            "messages": [{"role": "user", "content": prompt}]})
    return r.json()["choices"][0]["message"]["content"]

BACKENDS = {"ollama": ask_ollama, "anthropic": ask_anthropic, "openai": ask_openai}

@app.route("/api/chat", methods=["POST"])
def chat():
    prompt = request.json["prompt"]
    # RAG seam: retrieve(prompt) and prepend context here (Part D)
    answer = BACKENDS[BACKEND](prompt)
    return jsonify({"answer": answer})

@app.route("/")
def index():
    return send_from_directory("web", "index.html")

if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5000)
```

> Pin the Claude model string to whatever is current when you build; `claude-opus-4-8` is a placeholder. Check the Console for available model IDs.

### C3. The front end

Put a single `index.html` under `$BASILISK_HOME/web/` that POSTs to `/api/chat` and renders the reply. A minimal chat page (text box, send button, message list, `fetch("/api/chat")`) is enough; grow it from there. Keep it one file so it is easy to copy and iframe into a wiki later.

### C4. Run it

```bash
source "$BASILISK_HOME/venv/bin/activate"
source ~/.basilisk.env
python "$BASILISK_HOME/server.py"
# open http://127.0.0.1:5000
```

**Desktop start/stop (optional):** on Windows, a `.bat` that runs `wsl -d Ubuntu-24.04 -- bash -lc 'cd ~/basilisk && ./start.sh'` gives you a double-click launcher. Put `ollama serve` + `server.py` in `start.sh`.

---

## Part D. RAG over your write-ups (optional, the dormant seam)

This is what makes Basilisk learn from your own CTFs, runbooks, and disclosure write-ups without fine-tuning. Build it after the base works. The seam is already marked in `server.py`.

**Approach (retrieval first, training later):**

1. **Collect** your write-ups into one folder (markdown/PDF/docx). Convert everything to plain text or markdown first.
2. **Chunk + embed:** split into ~500-token chunks, embed each with a local embedding model.

```bash
source "$BASILISK_HOME/venv/bin/activate"
pip install chromadb sentence-transformers
ollama pull nomic-embed-text    # or embed via sentence-transformers locally
```

3. **Store** vectors in a local Chroma DB under `$BASILISK_HOME/rag/`.
4. **Retrieve** the top-k chunks for each prompt and prepend them as context in the `chat()` handler (the RAG seam).

Only reach for **LoRA/fine-tuning or an abliterated base** if a concrete gap shows up that RAG cannot close (for example the model refusing legitimate offensive/RE questions, or needing to internalise a style). Test the stock model on your actual workload first; if it does not refuse your work, you do not need abliteration. Staged, not all up front.

---

## Part E. Reverse-engineering toolchain

Static analysis of Android apps: identify the framework, decompile, grep the output for secrets, endpoints, BLE UUIDs, and crypto. This mirrors the reusable Flutter runbook and extends to React Native/Hermes and native Kotlin targets.

### E1. Install the tools

The RE toolchain is cross-platform (all of it runs on Linux, WSL2, and macOS). Commands below are **Ubuntu/Debian (apt)**. On **macOS**: `brew install openjdk@21 jadx android-platform-tools cmake ninja pkg-config icu4c capstone`, Ghidra via `brew install --cask ghidra`, and `pip install frida-tools hermes-dec pyelftools requests` (blutter needs those last two on mac). On other distros use your package manager; adb is in `android-tools`.

```bash
# Java (jadx, Ghidra need a JDK)
sudo apt -y install openjdk-21-jdk

# adb + fastboot
sudo apt -y install android-tools-adb android-tools-fastboot

# jadx (dex -> java decompiler), CLI + GUI
sudo apt -y install jadx         # or download a release zip for the newest version

# python venv for RE-specific tools (keep separate from the basilisk venv)
python3 -m venv "$RE_VENV"
source "$RE_VENV/bin/activate"
pip install frida-tools apkutils hermes-dec   # hermes-dec decompiles React Native/Hermes bundles

# blutter (Flutter libapp.so -> readable dart), build from source.
# Needs g++>=13 (Ubuntu 24.04 is fine; older releases are NOT) and handles arm64 libapp.so only.
sudo apt -y install python3-pyelftools python3-requests git cmake ninja-build \
    build-essential pkg-config libicu-dev libcapstone-dev
git clone https://github.com/worawit/blutter ~/blutter
# first run checks out + compiles a matching Dart SDK automatically

# Ghidra (native .so fallback when Flutter/Hermes isn't the whole story)
#   download the release zip, unzip, run ./ghidraRun  (needs JDK 21)
```

Tools summary:

| Tool | Role |
|---|---|
| `adb` | pull APKs off a device, list packages |
| `jadx` / `jadx-gui` | decompile DEX to readable Java (Kotlin, React Native JS-bridge glue) |
| `blutter` | recover Dart from a Flutter app's `libapp.so` (arm64 only) |
| `hermes-dec` | decompile React Native/Hermes bytecode bundles (`index.android.bundle`) |
| Ghidra / IDA | disassemble/decompile native `.so` when logic is in C/C++ |
| `frida` (optional) | dynamic confirmation; `frida-gadget` for unrooted devices |
| `openssl` | decode/verify keys and certs found in the app |
| `imagemagick` | handle extracted image/asset blobs |

### E2. Workspace layout

```bash
mkdir -p "$RE_HOME"
# per target:  ~/re/<target>/{apk,extracted,native,notes}
```

### E3. Get the app (the three acquisition paths)

**Path 1: APK file only (recommended default).** You already have the `.apk` (or split APKs). Just place it:

```bash
mkdir -p "$RE_HOME/TARGET/apk" && cp /path/to/TARGET.apk "$RE_HOME/TARGET/apk/"
```

**Path 2: Physical phone (for the exact shipped APK / hardware confirmation).**

```bash
adb devices                                   # confirm the phone is connected
adb shell pm list packages | grep -i TARGET   # find the package name
adb shell pm path com.vendor.target           # get the APK path(s) on device
adb pull /data/app/.../base.apk "$RE_HOME/TARGET/apk/"
```

> **WSL2 USB caveat.** WSL2 cannot see USB devices by default. Either run these `adb` commands on the **Windows host** (install platform-tools on Windows) and copy the pulled APK into WSL, or attach the phone into WSL with **`usbipd-win`** (`usbipd list`, `usbipd attach --busid <id> --wsl`). On **native Linux** this just works. Locked/unrootable phones (common) mean an **unrooted-only** workflow: no root, no `frida-server`, use `frida-gadget` if you need dynamic.

**Path 3: AVD (optional, dynamic confirmation only).**

```bash
sudo apt -y install android-sdk      # or Android Studio cmdline-tools
sdkmanager "platform-tools" "emulator" "system-images;android-34;google_apis;x86_64"
avdmanager create avd -n re -k "system-images;android-34;google_apis;x86_64"
emulator -avd re
```

> Expect friction: many commercial apps detect the emulator and refuse to run; ARM-native `.so` libraries may not execute on an x86_64 AVD; installing Play-protected apps is painful; and running an AVD **inside** WSL2 needs nested virtualisation and is not worth the pain. If you need an AVD, run it on the Windows host, not in WSL2.

### E4. Static analysis flow

```bash
source "$RE_VENV/bin/activate"
cd "$RE_HOME/TARGET"

# 1. unzip the APK
unzip -o apk/*.apk -d extracted/

# 2. identify the framework by what's in lib/
ls extracted/lib/arm64-v8a/
#   libflutter.so + libapp.so        -> Flutter   (use blutter)
#   libhermes.so + assets/*.bundle   -> React Native/Hermes (decompile the Hermes bundle)
#   neither, lots of classes.dex     -> native Kotlin/Java (jadx is enough)

# 3a. Flutter:
python3 ~/blutter/blutter.py extracted/lib/arm64-v8a out_blutter/
grep -riE "http|key|secret|uuid|aes|token" out_blutter/

# 3b. Kotlin/Java or RN glue:
jadx -d jadx_out extracted/*.dex        # or point jadx at the apk directly
grep -riE "http|BLE|UUID|AES|password|BASE64" jadx_out/sources/

# 4. native fallback for crypto/BLE logic in C/C++:
#    open the relevant lib/arm64-v8a/*.so in Ghidra, find the command/crypto routines
```

### E5. What to look for (disclosure targets)

- Hardcoded symmetric keys (and the classic key==IV mistake).
- BLE service/characteristic UUIDs and the command framing.
- CRC-only "auth" on firmware/command paths (integrity, not authentication).
- Hardcoded provisioning passwords, internal hostnames left in the bundle.
- Whether the **cloud** tier is clean (HTTPS, dynamic bearer) while the **local/BLE** tier reuses a shared SDK with the weakness. Check both; a "clean" cloud app can still carry the product-line BLE findings in its own DEX.

Write findings up per target, keep it to vendor disclosure, static only, hardware only on units you own.

---

## 6. Verification checklist

- [ ] Ollama detects your accelerator (NVIDIA `nvidia-smi` / AMD `rocminfo` / Vulkan or Metal in the serve log), local-model brain.
- [ ] `ollama ps` shows the model at 100% GPU, no CPU spill.
- [ ] `BASILISK_MODEL` in `~/.basilisk.env` matches `ollama show basilisk --modelfile | head -1` on the reference machine.
- [ ] Web UI at `http://127.0.0.1:5000` returns an answer.
- [ ] Switching `BASILISK_BACKEND` between `ollama` and `anthropic` changes the brain with no code edit.
- [ ] `adb devices` or an APK in `~/re/TARGET/apk/` (whichever path you chose).
- [ ] `jadx`, `blutter`, Ghidra all launch.
- [ ] A test APK unzips, framework is identified, and a grep over decompiled output returns results.

---

## 7. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `nvidia-smi` not found in WSL | Windows NVIDIA driver too old, or run `wsl --shutdown` then reopen |
| AMD GPU ignored, runs on CPU | ROCm v7/HIP7 not installed, card not a supported gfx target, or on WSL2 (limited) → use native Linux ROCm or the Vulkan backend |
| Apple Mac runs on CPU not Metal | rare; reinstall Ollama. For best Apple performance pull the `qwen3.8:27b-mlx` tag |
| `ollama ps` shows CPU split, slow tokens | context too large (default is already Q4_K_M, no smaller standard quant): lower `num_ctx` first, then drop to a smaller base model if still spilling |
| model tag not found on pull | Ollama older than v0.32.12, or you copied the wrong tag; update Ollama, re-run `ollama list` on the reference box |
| Claude backend 401 | `ANTHROPIC_API_KEY` not sourced into the server's environment |
| `adb devices` empty in WSL2 | USB not passed through; use `usbipd-win` or run adb on the Windows host |
| blutter fails | missing cmake/ninja, or it could not match a dart SDK; check its first-run log |
| Ghidra won't start | needs JDK 21; `java -version` to confirm |
| AVD won't run the target app | emulator detection or ARM-only libs; use a physical phone instead |

---

### Appendix A: confirming the model tag

The reference base is `qwen3.8:27b` (wrapped as `basilisk:latest`). If you ever need to re-confirm against the live box:

```bash
ollama show basilisk --modelfile | head -1   # the FROM line is the answer
```

### Appendix B: web search add-on (optional)

The working reference build also has live web search bolted on: a localhost-only SearXNG container (`-p 127.0.0.1:8888:8080`), and a tool-calling loop where the Ollama `/api/chat` endpoint emits `web_search` calls the server executes and feeds back. It auto-disables on any turn with a file attachment to avoid leaking sensitive content into search queries. Build this after the base and RAG work; it is not required for core Basilisk.
