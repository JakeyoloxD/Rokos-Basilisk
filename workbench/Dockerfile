# The workbench: Hermes orchestrator + REA (RE over MCP) + native RE engines.
# Hermes itself is installed at RUNTIME into the persistent volume (its program
# and state both live under ~/.hermes, which is a mounted volume), so this image
# bakes the heavy, static prerequisites and the entrypoint wires Hermes up on
# first boot.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# ---- Base toolchain + REA's native-RE prerequisites -----------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl wget git unzip xz-utils jq openssl \
      build-essential cmake ninja-build pkg-config \
      python3 python3-venv python3-pip \
      android-tools-adb jadx \
      libicu-dev libcapstone-dev \
    && rm -rf /var/lib/apt/lists/*

# ---- Node.js 24 (REA needs >=22.23.4; Hermes uses its own bundled node) ----
RUN curl -fsSL https://deb.nodesource.com/setup_24.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# ---- JDK 25 (Ghidra 12.x needs >=25; Temurin via Adoptium API) -------------
RUN mkdir -p /opt/jdk \
    && curl -fsSL "https://api.adoptium.net/v3/binary/latest/25/ga/linux/x64/jdk/hotspot/normal/eclipse" \
       | tar -xz -C /opt/jdk --strip-components=1
ENV JAVA_HOME=/opt/jdk
ENV PATH="/opt/jdk/bin:${PATH}"

# ---- Ghidra (latest release, resolved at build so it never goes stale) -----
RUN set -euo pipefail; \
    url=$(curl -fsSL https://api.github.com/repos/NationalSecurityAgency/ghidra/releases/latest \
          | grep -oE 'https://[^"]*ghidra_[0-9.]+_PUBLIC_[0-9]+\.zip' | head -1); \
    echo "Ghidra: $url"; \
    curl -fsSL "$url" -o /tmp/ghidra.zip; \
    unzip -q /tmp/ghidra.zip -d /opt; \
    rm /tmp/ghidra.zip; \
    mv /opt/ghidra_* /opt/ghidra
ENV GHIDRA_INSTALL_DIR=/opt/ghidra

# ---- REA, global and pinned so the MCP server starts fast ------------------
RUN npm install -g rea-agents@latest

# ---- blutter (Flutter libapp.so -> Dart), from BUILDING_BASILISK ----------
RUN pip install --break-system-packages pyelftools requests \
    && git clone --depth 1 https://github.com/worawit/blutter /opt/blutter || true

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

WORKDIR /root
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
