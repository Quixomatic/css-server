# Counter-Strike: Source Dedicated Server

Modern Docker image for Counter-Strike: Source with MetaMod and SourceMod pre-installed.

## Quick Start (Pull from Registry)

```bash
# Just run it - pulls from GitHub Container Registry
docker run -d --net=host \
  -e CSS_HOSTNAME="My Server" \
  -e RCON_PASSWORD="changeme" \
  -e CSS_BOT_QUOTA=10 \
  -v ./data/cstrike:/home/steam/css/cstrike \
  ghcr.io/quiomatic/css-server:latest
```

Or use Docker Compose / Dockge - see `compose.yaml`.

## Build Locally (Optional)

```bash
# 1. Copy environment file and configure
cp .env.example .env

# 2. Build and run
docker compose up -d --build

# 3. View logs
docker compose logs -f
```

## Features

- Ubuntu 22.04 LTS base
- MetaMod:Source 1.12.x (auto-downloaded)
- SourceMod 1.12.x (auto-downloaded)
- 40+ configurable environment variables
- Volume mounts for easy customization
- Non-root user for security
- Health checks
- Dockge compatible

## Configuration

All settings can be configured via environment variables in `.env` or `compose.yaml`.

### Key Settings

| Variable | Default | Description |
|----------|---------|-------------|
| `CSS_HOSTNAME` | Counter-Strike Source Server | Server name |
| `CSS_PASSWORD` | (empty) | Join password |
| `RCON_PASSWORD` | (empty) | Admin password |
| `CSS_MAP` | de_dust2 | Starting map |
| `CSS_MAXPLAYERS` | 24 | Max players |
| `CSS_TICKRATE` | 66 | Server tickrate |
| `CSS_BOT_QUOTA` | 0 | Number of bots |
| `STEAM_GSLT` | (empty) | Required for public servers |
| `CSS_SYNC_ADDONS` | 1 | Refresh MetaMod/SourceMod binaries, extensions and gamedata from the image on every start (set `0` to disable) |

See `.env.example` for all options.

## Volume Mounts

Mount individual folders for full control:

```yaml
volumes:
  - ./cfg:/home/steam/css/cstrike/cfg           # Server configs
  - ./addons:/home/steam/css/cstrike/addons     # MetaMod + SourceMod + plugins
  - ./maps:/home/steam/css/cstrike/maps         # Custom maps
  - ./sound:/home/steam/css/cstrike/sound       # Custom sounds
  - ./materials:/home/steam/css/cstrike/materials # Textures
  - ./models:/home/steam/css/cstrike/models     # Models
  - ./logs:/home/steam/css/cstrike/logs         # Server logs
```

On first run, empty volumes are automatically populated with defaults.

### Volume Permissions

The container runs as user `steam` (UID 1000). Set ownership and permissions on your host:

```bash
# Set ownership to match container user
sudo chown -R 1000:1000 /path/to/your/stack/

# Set directory permissions
sudo chmod -R 755 /path/to/your/stack/
```

#### Permission Reference (755 - Recommended for directories)

|        | Read | Write | Execute |
|--------|:----:|:-----:|:-------:|
| User   |  ✓   |   ✓   |    ✓    |
| Group  |  ✓   |       |    ✓    |
| Other  |  ✓   |       |    ✓    |

#### Permission Reference (775 - More permissive alternative)

|        | Read | Write | Execute |
|--------|:----:|:-----:|:-------:|
| User   |  ✓   |   ✓   |    ✓    |
| Group  |  ✓   |   ✓   |    ✓    |
| Other  |  ✓   |       |    ✓    |

#### Permission Reference (644 - For files if needed)

|        | Read | Write | Execute |
|--------|:----:|:-----:|:-------:|
| User   |  ✓   |   ✓   |         |
| Group  |  ✓   |       |         |
| Other  |  ✓   |       |         |

**Owner UID:** `1000`

#### Folder Write Requirements

| Folder | Needs Write | Description |
|--------|-------------|-------------|
| `cfg/` | Yes | Configs, ban lists, env_settings.cfg |
| `addons/` | Yes | SourceMod data, logs, plugin storage |
| `maps/` | No | Custom map files (.bsp) |
| `sound/` | No | Custom sounds |
| `materials/` | No | Textures, sprays |
| `models/` | No | Player/weapon models |
| `logs/` | Yes | Server logs |

## Updating In Place

Open a shell in the running container (Dockge: container > **>_ bash**, or `docker exec -it <container> bash`) and use `css-update`:

```bash
css-update status              # installed vs latest vs image versions
css-update all                 # SourceMod + MetaMod + SM-RIPExt + Soccer Mod
css-update sourcemod           # latest SourceMod (binaries, extensions, gamedata)
css-update metamod             # latest MetaMod:Source
css-update ripext              # latest SM-RIPExt
css-update soccermod           # latest Soccer Mod release (or: css-update soccermod v1.5.27)
css-update soccermod --maps --skins   # also pull the release's maps / skins
```

Add `--force` to reinstall even when already up to date.

- Only engine files are replaced. Your plugins, configs, data and any extensions you added are left alone.
- Soccer Mod: the plugin and its materials/models/sounds are updated. New `cfg/sm_soccermod` files are added, but existing ones are never overwritten. The previous plugin is kept as `soccer_mod.smx.bak`.
- MetaMod/SourceMod/extension updates need a container restart. A Soccer Mod update loads on the next map change.
- At startup the container also copies engine files from the image, but **only if the image's build is newer** than what's installed, so in-place updates aren't rolled back. Set `CSS_SYNC_ADDONS=0` to turn this off.

## Adding Admins

Edit `data/cstrike/addons/sourcemod/configs/admins_simple.ini`:

```ini
"STEAM_0:1:12345678"    "99:z"    ; YourName - Root Admin
```

## Adding Plugins

1. Download `.smx` file from [AlliedModders](https://forums.alliedmods.net/)
2. Copy to `data/cstrike/addons/sourcemod/plugins/`
3. Restart server or use RCON: `sm plugins refresh`

## Commands

```bash
make build      # Build image
make run        # Start server
make stop       # Stop server
make logs       # View logs
make shell      # Shell access
make test       # Run tests
make update     # Update CS:S
```

## Public Server Setup

1. Get a Game Server Login Token at https://steamcommunity.com/dev/managegameservers
2. Use App ID `240` (not 232330)
3. Set `STEAM_GSLT=your_token` in `.env`

## Ports

| Port | Protocol | Purpose |
|------|----------|---------|
| 27015 | TCP/UDP | Game + RCON |
| 27020 | UDP | Client |
| 27005 | UDP | HLTV |
| 26901 | UDP | NAT |

## Ecosystem

This is the base server image. Game-specific images extend it with mods, maps, and configs.

| Project | Description | Image |
|---------|-------------|-------|
| [css-server](https://github.com/Quixomatic/css-server) (this) | Base CS:S server with MetaMod + SourceMod | `ghcr.io/quixomatic/css-server` |
| [css-soccer-server](https://github.com/Quixomatic/css-soccer-server) | Soccer server (extends css-server) | `ghcr.io/quixomatic/css-soccer-server` |
| [soccer-mod](https://github.com/Quixomatic/soccer-mod) | SourcePawn soccer plugin | - |
| [soccer-stats](https://github.com/Quixomatic/soccer-stats) | Web stats viewer | `ghcr.io/quixomatic/soccer-stats` |

```
css-server (base image)
  └── css-soccer-server (extends with Soccer Mod + maps + skins)
        ├── soccer-mod (.smx plugin from GitHub releases)
        ├── mariadb (stats database)
        └── soccer-stats (web frontend for stats)
```

## License

MIT
