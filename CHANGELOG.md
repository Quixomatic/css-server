# Changelog

## 1.1.3

### Fixes
- **CS:S 64-bit crash after the Dec 15, 2026 update**: ships a SourceMod gamedata override (`gamedata/sm-cstrike.games/custom/game.css.linux64-fix.txt`) with corrected linux64 `CTTeamScoreOffset`/`TTeamScoreOffset` (35/53). SourceMod's fix only updated 32-bit Linux, so any plugin calling `CS_SetTeamScore`/`CS_GetTeamScore` (e.g. Soccer Mod on round start) crashed the server. Verified against the new `server_srv.so` (`CCSGameRules::CheckWinLimit` disassembly)

### Changes
- Startup sync / `css-update sync-image` now always installs the image's `gamedata/*/custom/` overrides, so existing `addons/` volumes get gamedata fixes too. Your own custom gamedata files are left alone

---

## 1.1.2

### Changes
- Rebuild with the latest SourceMod 1.12 (git7267) and CS:S dedicated server files from Steam
- Docker Hub mirror no longer fails on a flaky GHCR login (the image is public, so the pull falls back to anonymous)

---

## 1.1.1

### Fixes
- Image build: resolve the latest SM-RIPExt release via GitHub's `/releases/latest` redirect instead of the rate-limited GitHub API (the 1.1.0 build failed on this)
- `css-update`: same redirect-based lookup for SM-RIPExt and Soccer Mod releases

---

## 1.1.0

### Features
- **`css-update` tool**: update SourceMod, MetaMod, SM-RIPExt and Soccer Mod in place from the container shell (`css-update status`, `css-update all`, `css-update soccermod [vX.Y.Z] --maps --skins`). Only engine files and Soccer Mod plugin/assets are replaced; configs, plugins, data and custom extensions are kept
- **Engine file sync on startup**: a mounted `addons/` volume now gets the image's newer MetaMod/SourceMod/RIPExt binaries, extensions and gamedata automatically. It never downgrades files updated with `css-update`. Disable with `CSS_SYNC_ADDONS=0`

### Changes
- Rebuilt with the latest SourceMod 1.12 (git7264), MetaMod 1.12 (git1231) and CS:S server files
- SM-RIPExt version recorded in the image so updates can be tracked
- CI: bumped to current GitHub Actions majors (checkout v7, Docker actions v4/v6/v7, dockerhub-description v5, all on Node 24) and always pull the latest base image

---

## 1.0.2

### Changes
- Rebuild with latest CS:S dedicated server files from Steam
- CI cache-bust (`STEAM_CACHE_BUST` build arg) so every release re-downloads CS:S/TF2 game files instead of reusing cached layers

---

## 1.0.1

### Changes
- OCI standard labels in Dockerfile (source, description, vendor) for Docker Hub integration
- Tag-based build triggers: Docker image only builds on version tags, not every push
- Docker Hub workflow: version tags (1.0.1, 1.0), README sync as overview, aggressive disk cleanup
- Release skill for streamlined version bumps

---

## 1.0.0

### Features
- Base CS:S dedicated server Docker image (Ubuntu 22.04)
- SteamCMD + CS:S dedicated server (64-bit, App ID 232330)
- 64-bit binary workaround: copies srcds_linux64 and libsteam_api.so from TF2 (Valve Issue #7057)
- MetaMod:Source 1.12 (64-bit)
- SourceMod 1.12 (64-bit)
- SM-RIPExt 1.3.2 (REST in Pawn) extension for HTTP/JSON support
- Volume auto-population: empty mounted volumes get populated with defaults from image
- Non-root container running as `steam` user (UID 1000)
- Entrypoint script with environment variable to server.cfg mapping
- Default server configs (server.cfg, mapcycle.txt, etc.)
- Default SourceMod configs (admins, databases, etc.)
- Health check via pgrep for srcds_linux64
- Docker Hub and GHCR publishing via GitHub Actions

---
