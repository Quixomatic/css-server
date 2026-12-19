# Counter-Strike: Source Dedicated Server
# Modern Docker image with MetaMod + SourceMod support

FROM ubuntu:22.04

LABEL org.opencontainers.image.source="https://github.com/Quixomatic/css-server"
LABEL org.opencontainers.image.description="Counter-Strike: Source dedicated server with MetaMod, SourceMod, and SM-RIPExt"
LABEL org.opencontainers.image.url="https://github.com/Quixomatic/css-server"
LABEL org.opencontainers.image.documentation="https://github.com/Quixomatic/css-server#readme"
LABEL org.opencontainers.image.vendor="Quixomatic"

# Build arguments for versioning
ARG METAMOD_VERSION=1.12
ARG SOURCEMOD_VERSION=1.12

# Prevent interactive prompts during build
ENV DEBIAN_FRONTEND=noninteractive

# Install dependencies
# - 64-bit libraries for srcds (CS:S got 64-bit support Feb 2025)
# - 32-bit libraries kept for SteamCMD compatibility
# - wget, curl, ca-certificates: downloading
# - unzip: extracting plugins
RUN dpkg --add-architecture i386 && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        wget \
        curl \
        ca-certificates \
        unzip \
        locales \
        # 64-bit libraries for CS:S
        libstdc++6 \
        libc6 \
        libcurl4 \
        # 32-bit libraries for SteamCMD
        lib32gcc-s1 \
        lib32stdc++6 \
        lib32z1 \
        libc6-i386 \
    && rm -rf /var/lib/apt/lists/* \
    && locale-gen en_US.UTF-8

# Set locale
ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# Create non-root user for security
RUN useradd -m -d /home/steam -s /bin/bash steam
WORKDIR /home/steam

# Switch to steam user for installation
USER steam

# Install SteamCMD
RUN mkdir -p /home/steam/steamcmd && \
    cd /home/steam/steamcmd && \
    wget -qO- https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz | tar xvz

# Update SteamCMD first (required before downloading apps)
RUN /home/steam/steamcmd/steamcmd.sh +quit

# Cache-bust: CI passes a unique value per run so the SteamCMD layers below
# always re-download the latest CS:S/TF2 builds instead of reusing cached layers
ARG STEAM_CACHE_BUST=0

# Install Counter-Strike: Source Dedicated Server
# App ID 232330 = CS:S Dedicated Server
# Retry up to 3 times as SteamCMD can be flaky
RUN for i in 1 2 3; do \
        /home/steam/steamcmd/steamcmd.sh \
            +force_install_dir /home/steam/css \
            +login anonymous \
            +app_update 232330 validate \
            +quit \
        && break || sleep 5; \
    done && test -f /home/steam/css/srcds_run

# Install TF2 Dedicated Server temporarily to get 64-bit binaries
# CS:S is missing srcds_linux64, srcds_run_64, and libsteam_api.so (Valve Issue #7057)
# App ID 232250 = TF2 Dedicated Server
RUN for i in 1 2 3; do \
        /home/steam/steamcmd/steamcmd.sh \
            +force_install_dir /home/steam/tf2 \
            +login anonymous \
            +app_update 232250 validate \
            +quit \
        && break || sleep 5; \
    done && test -f /home/steam/tf2/srcds_linux64

# Copy missing 64-bit files from TF2 to CS:S (Valve Issue #7057 workaround)
RUN cp /home/steam/tf2/srcds_linux64 /home/steam/css/ && \
    cp /home/steam/tf2/srcds_run_64 /home/steam/css/ && \
    cp /home/steam/tf2/bin/linux64/libsteam_api.so /home/steam/css/bin/linux64/

# Create symlinks for 64-bit server binaries (*_srv.so -> *.so)
RUN cd /home/steam/css/bin/linux64 && \
    for file in *_srv.so; do \
        target=$(echo "$file" | sed 's/_srv//'); \
        ln -sf "$file" "$target"; \
    done

# Clean up TF2 files to save space (~8GB)
RUN rm -rf /home/steam/tf2

# Create Steam SDK symlinks for both 32-bit (SteamCMD) and 64-bit (CS:S)
RUN mkdir -p /home/steam/.steam/sdk32 /home/steam/.steam/sdk64 && \
    ln -sf /home/steam/steamcmd/linux32/steamclient.so /home/steam/.steam/sdk32/steamclient.so && \
    ln -sf /home/steam/steamcmd/linux64/steamclient.so /home/steam/.steam/sdk64/steamclient.so && \
    ln -sf /home/steam/steamcmd/linux64/steamclient.so /home/steam/css/bin/linux64/steamclient.so

# Install MetaMod:Source 1.12 (64-bit - CS:S got 64-bit support Feb 2025)
RUN echo "Installing MetaMod:Source ${METAMOD_VERSION} (64-bit)..." && \
    METAMOD_URL=$(curl -sL "https://mms.alliedmods.net/mmsdrop/${METAMOD_VERSION}/mmsource-latest-linux") && \
    wget -q "https://mms.alliedmods.net/mmsdrop/${METAMOD_VERSION}/${METAMOD_URL}" -O /tmp/metamod.tar.gz && \
    tar -xzf /tmp/metamod.tar.gz -C /home/steam/css/cstrike && \
    rm /tmp/metamod.tar.gz && \
    echo "MetaMod installed: ${METAMOD_URL}"

# Install SourceMod 1.12 (64-bit)
RUN echo "Installing SourceMod ${SOURCEMOD_VERSION} (64-bit)..." && \
    SM_URL=$(curl -sL "https://sm.alliedmods.net/smdrop/${SOURCEMOD_VERSION}/sourcemod-latest-linux") && \
    wget -q "https://sm.alliedmods.net/smdrop/${SOURCEMOD_VERSION}/${SM_URL}" -O /tmp/sourcemod.tar.gz && \
    tar -xzf /tmp/sourcemod.tar.gz -C /home/steam/css/cstrike && \
    rm /tmp/sourcemod.tar.gz && \
    echo "SourceMod installed: ${SM_URL}"

# Install SM-RIPExt (REST in Pawn) - HTTP/JSON extension for SourceMod
RUN echo "Installing SM-RIPExt..." && \
    RIPEXT_VERSION=$(curl -fsSLI -o /dev/null -w '%{url_effective}' --retry 3 https://github.com/ErikMinekus/sm-ripext/releases/latest | sed 's#.*/tag/##') && \
    [ -n "$RIPEXT_VERSION" ] && \
    wget -q "https://github.com/ErikMinekus/sm-ripext/releases/download/${RIPEXT_VERSION}/sm-ripext-${RIPEXT_VERSION}-linux.zip" -O /tmp/ripext.zip && \
    unzip -qo /tmp/ripext.zip -d /home/steam/css/cstrike && \
    rm /tmp/ripext.zip && \
    echo "${RIPEXT_VERSION}" > /home/steam/css/cstrike/addons/sourcemod/extensions/.ripext_version && \
    echo "SM-RIPExt installed: ${RIPEXT_VERSION}"

# Create MetaMod VDF loader (64-bit path for CS:S Feb 2025 update)
RUN echo '"Plugin"' > /home/steam/css/cstrike/addons/metamod.vdf && \
    echo '{' >> /home/steam/css/cstrike/addons/metamod.vdf && \
    echo '    "file" "../cstrike/addons/metamod/bin/linux64/server"' >> /home/steam/css/cstrike/addons/metamod.vdf && \
    echo '}' >> /home/steam/css/cstrike/addons/metamod.vdf

# Copy configuration files
COPY --chown=steam:steam dist/cstrike/cfg/ /home/steam/css/cstrike/cfg/
COPY --chown=steam:steam dist/cstrike/addons/sourcemod/configs/ /home/steam/css/cstrike/addons/sourcemod/configs/
# Gamedata overrides (gamedata/<name>.games/custom/) - e.g. CS:S linux64 team score offsets for the Dec 15, 2026 update
COPY --chown=steam:steam dist/cstrike/addons/sourcemod/gamedata/ /home/steam/css/cstrike/addons/sourcemod/gamedata/
COPY --chown=steam:steam dist/cstrike/addons/metamod.vdf /home/steam/css/cstrike/addons/metamod.vdf

# Create backup of default files for volume initialization
# This allows the entrypoint to populate empty mounted volumes with defaults
RUN mkdir -p /home/steam/css-defaults && \
    cp -r /home/steam/css/cstrike/cfg /home/steam/css-defaults/ && \
    cp -r /home/steam/css/cstrike/addons /home/steam/css-defaults/ && \
    cp -r /home/steam/css/cstrike/maps /home/steam/css-defaults/

# Copy entrypoint script
COPY --chown=steam:steam scripts/entrypoint.sh /home/steam/entrypoint.sh
RUN chmod +x /home/steam/entrypoint.sh

# In-place updater for SourceMod/MetaMod/SM-RIPExt/Soccer Mod (run `css-update help`)
COPY --chmod=755 scripts/css-update.sh /usr/local/bin/css-update

# Copy test script
COPY --chown=steam:steam tests/ /home/steam/tests/
RUN chmod +x /home/steam/tests/*.sh 2>/dev/null || true

# === ENVIRONMENT VARIABLES ===
# Only essential variables with defaults - gameplay settings come from server.cfg

# Server Identity
ENV CSS_HOSTNAME="Counter-Strike Source Server"
# CSS_PASSWORD and RCON_PASSWORD should be set at runtime

# Network
ENV CSS_PORT="27015"
ENV CSS_MAXPLAYERS="24"
ENV CSS_TICKRATE="66"

# Starting Map
ENV CSS_MAP="de_dust2"

# Steam
ENV STEAM_GSLT=""

# Expose ports
# 27015/tcp - RCON
# 27015/udp - Game traffic
# 27020/udp - Client port
# 27005/udp - HLTV
# 26901/udp - NAT traversal
EXPOSE 27015/tcp 27015/udp 27020/udp 27005/udp 26901/udp

# Health check (64-bit server)
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD pgrep -f srcds_linux64 || exit 1

ENTRYPOINT ["/home/steam/entrypoint.sh"]
