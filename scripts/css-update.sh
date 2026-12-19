#!/bin/bash
# ============================================
# css-update - update server add-ons in place
# ============================================
# Run from the container shell (e.g. Dockge > container > shell):
#
#   css-update status              Show installed vs latest versions
#   css-update all                 Update SourceMod, MetaMod, SM-RIPExt and Soccer Mod
#   css-update sourcemod           Latest SourceMod (binaries, extensions, gamedata)
#   css-update metamod             Latest MetaMod:Source (binaries)
#   css-update ripext              Latest SM-RIPExt extension
#   css-update soccermod [vX.Y.Z]  Soccer Mod release (plugin, assets, new cfg files)
#        --maps                    ...also install the release's maps
#        --skins                   ...also install the release's skins
#   css-update sync-image          Copy engine files from the image if they are newer
#                                  (runs automatically at container start)
#
#   --force   reinstall even if already up to date
#
# Only engine files are replaced. Plugins, configs, data, translations and any
# extensions you added yourself are left alone. Soccer Mod cfg files are only
# added if missing, never overwritten.
#
# Env: SOURCEMOD_VERSION / METAMOD_VERSION pick the branch (default 1.12).

set -euo pipefail

CSTRIKE="${CSS_CSTRIKE_DIR:-/home/steam/css/cstrike}"
ADDONS="$CSTRIKE/addons"
DEFAULTS="${CSS_DEFAULTS_DIR:-/home/steam/css-defaults}"
SM_BRANCH="${SOURCEMOD_VERSION:-1.12}"
MM_BRANCH="${METAMOD_VERSION:-1.12}"
SOCCER_REPO="Quixomatic/soccer-mod"
RIPEXT_REPO="ErikMinekus/sm-ripext"
RIPEXT_MARKER="sourcemod/extensions/.ripext_version"
SOCCER_MARKER="sourcemod/data/.soccer_mod_version"

FORCE=0
WITH_MAPS=0
WITH_SKINS=0
RESTART_NEEDED=0
MAPCHANGE_NEEDED=0

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC} $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $*"; }
err()     { echo -e "${RED}[ERROR]${NC} $*" >&2; }
section() { echo -e "${CYAN}=== $* ===${NC}"; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
tmpdir() { mktemp -d -p "$TMP"; }

# fetch URL FILE - download with retries (no partial streams piped into tar)
fetch() { curl -fsSL --retry 4 --retry-delay 3 --retry-all-errors "$1" -o "$2"; }

# --------------------------------------------
# Version detection
# --------------------------------------------
# SourceMod: build number from "1.12.0.7264" baked into sourcemod.logic.so
sm_build() {
    local f="$1/sourcemod/bin/x64/sourcemod.logic.so"
    [ -f "$f" ] || f="$1/sourcemod/bin/sourcemod.logic.so"
    [ -f "$f" ] || return 0
    grep -aoE -m1 '1\.[0-9]+\.[0-9]+\.[0-9]{3,}' "$f" | head -1 || true
}

# MetaMod: "1.12.0-dev+1231" baked into metamod.2.css.so
mm_build() {
    local f="$1/metamod/bin/linux64/metamod.2.css.so"
    [ -f "$f" ] || f="$1/metamod/bin/metamod.2.css.so"
    [ -f "$f" ] || return 0
    grep -aoE -m1 '1\.[0-9]+\.[0-9]+-dev\+[0-9]+' "$f" | head -1 || true
}

ripext_ver() { cat "$1/$RIPEXT_MARKER" 2>/dev/null | tr -d '[:space:]' || true; }
soccer_ver() { cat "$ADDONS/$SOCCER_MARKER" 2>/dev/null | tr -d '[:space:]' || true; }

# Comparable number: last numeric group (build number), or full semver for ripext
build_num() { echo "$1" | grep -oE '[0-9]+$' || echo 0; }

# version_gt A B  -> true if A is newer than B (B empty counts as oldest)
version_gt() {
    [ -z "$1" ] && return 1
    [ -z "$2" ] && return 0
    [ "$1" = "$2" ] && return 1
    [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

latest_sm_file()  { curl -fsSL "https://sm.alliedmods.net/smdrop/${SM_BRANCH}/sourcemod-latest-linux"; }
latest_mm_file()  { curl -fsSL "https://mms.alliedmods.net/mmsdrop/${MM_BRANCH}/mmsource-latest-linux"; }
# Resolve via the /releases/latest redirect (no GitHub API rate limit)
latest_gh_tag()   { curl -fsSLI -o /dev/null -w '%{url_effective}' --retry 3 "https://github.com/$1/releases/latest" | grep -o '/tag/.*' | sed 's#^/tag/##'; }

# "sourcemod-1.12.0-git7264-linux.tar.gz" -> 7264
file_build() { echo "$1" | grep -oE 'git[0-9]+' | grep -oE '[0-9]+'; }

# --------------------------------------------
# Copy helpers
# --------------------------------------------
# Overwrite engine files from SRC addons dir into the live addons dir
copy_dirs() {
    local src="$1"; shift
    local sub ok=0
    for sub in "$@"; do
        [ -d "$src/$sub" ] || continue
        if mkdir -p "$ADDONS/$sub" && cp -rf "$src/$sub/." "$ADDONS/$sub/"; then
            info "Updated addons/$sub"
        else
            err "Could not write addons/$sub (check volume permissions / run as the steam user)"
            ok=1
        fi
    done
    return $ok
}

fix_owner() {
    # If run as root (docker exec -u root), hand files back to the server user
    if [ "$(id -u)" = "0" ] && id steam >/dev/null 2>&1; then
        chown -R steam:steam "$@" 2>/dev/null || true
    fi
}

# --------------------------------------------
# Updaters
# --------------------------------------------
update_sourcemod() {
    section "SourceMod ${SM_BRANCH}"
    local file have latest d
    file=$(latest_sm_file) && [ -n "$(file_build "$file")" ] || { err "Could not reach sm.alliedmods.net"; return 1; }
    have=$(sm_build "$ADDONS"); latest="$(file_build "$file")"
    info "Installed: ${have:-none}   Latest: ${SM_BRANCH}.0.${latest}"
    if [ $FORCE -eq 0 ] && [ -n "$have" ] && [ "$(build_num "$have")" -ge "$latest" ]; then
        info "Already up to date"; return 0
    fi
    d=$(tmpdir)
    info "Downloading $file..."
    if ! { fetch "https://sm.alliedmods.net/smdrop/${SM_BRANCH}/${file}" "$d/sm.tar.gz" \
           && tar xzf "$d/sm.tar.gz" -C "$d" && [ -d "$d/addons/sourcemod/bin" ]; }; then
        err "Download/extract failed - nothing was changed"; return 1
    fi
    copy_dirs "$d/addons" sourcemod/bin sourcemod/extensions sourcemod/gamedata || return 1
    fix_owner "$ADDONS/sourcemod"
    info "SourceMod now: $(sm_build "$ADDONS")"
    RESTART_NEEDED=1
}

update_metamod() {
    section "MetaMod:Source ${MM_BRANCH}"
    local file have latest d
    file=$(latest_mm_file) && [ -n "$(file_build "$file")" ] || { err "Could not reach mms.alliedmods.net"; return 1; }
    have=$(mm_build "$ADDONS"); latest="$(file_build "$file")"
    info "Installed: ${have:-none}   Latest: build ${latest}"
    if [ $FORCE -eq 0 ] && [ -n "$have" ] && [ "$(build_num "$have")" -ge "$latest" ]; then
        info "Already up to date"; return 0
    fi
    d=$(tmpdir)
    info "Downloading $file..."
    if ! { fetch "https://mms.alliedmods.net/mmsdrop/${MM_BRANCH}/${file}" "$d/mm.tar.gz" \
           && tar xzf "$d/mm.tar.gz" -C "$d" && [ -d "$d/addons/metamod/bin" ]; }; then
        err "Download/extract failed - nothing was changed"; return 1
    fi
    copy_dirs "$d/addons" metamod/bin || return 1
    fix_owner "$ADDONS/metamod"
    info "MetaMod now: $(mm_build "$ADDONS")"
    RESTART_NEEDED=1
}

update_ripext() {
    section "SM-RIPExt"
    local tag have d
    tag=$(latest_gh_tag "$RIPEXT_REPO") || true
    [ -n "$tag" ] || { err "Could not get latest SM-RIPExt release from GitHub"; return 1; }
    have=$(ripext_ver "$ADDONS")
    info "Installed: ${have:-unknown}   Latest: ${tag}"
    if [ $FORCE -eq 0 ] && [ "$have" = "$tag" ]; then
        info "Already up to date"; return 0
    fi
    d=$(tmpdir)
    info "Downloading sm-ripext-${tag}-linux.zip..."
    if ! { fetch "https://github.com/${RIPEXT_REPO}/releases/download/${tag}/sm-ripext-${tag}-linux.zip" "$d/ripext.zip" \
           && unzip -qo "$d/ripext.zip" -d "$d/x" && [ -d "$d/x/addons/sourcemod/extensions" ]; }; then
        err "Download/extract failed - nothing was changed"; return 1
    fi
    copy_dirs "$d/x/addons" sourcemod/extensions || return 1
    # CA bundle lives in configs - only add it if missing
    if [ -f "$d/x/addons/sourcemod/configs/ripext/ca-bundle.crt" ] && [ ! -f "$ADDONS/sourcemod/configs/ripext/ca-bundle.crt" ]; then
        mkdir -p "$ADDONS/sourcemod/configs/ripext"
        cp "$d/x/addons/sourcemod/configs/ripext/ca-bundle.crt" "$ADDONS/sourcemod/configs/ripext/"
        info "Added configs/ripext/ca-bundle.crt"
    fi
    echo "$tag" > "$ADDONS/$RIPEXT_MARKER"
    fix_owner "$ADDONS/sourcemod/extensions" "$ADDONS/sourcemod/configs/ripext"
    RESTART_NEEDED=1
}

update_soccermod() {
    local tag="${1:-}"
    section "Soccer Mod"
    if [ -z "$tag" ]; then
        tag=$(latest_gh_tag "$SOCCER_REPO") || true
        [ -n "$tag" ] || { err "Could not get latest Soccer Mod release from GitHub"; return 1; }
    fi
    [[ "$tag" == v* ]] || tag="v$tag"
    local have; have=$(soccer_ver)
    info "Installed: ${have:-unknown}   Target: ${tag}"
    if [ $FORCE -eq 0 ] && [ "$have" = "$tag" ] && [ $WITH_MAPS -eq 0 ] && [ $WITH_SKINS -eq 0 ]; then
        info "Already up to date"; return 0
    fi

    local base="https://github.com/${SOCCER_REPO}/releases/download/${tag}" d
    d=$(tmpdir)
    info "Downloading soccer-mod-${tag}.zip..."
    fetch "${base}/soccer-mod-${tag}.zip" "$d/sm.zip" || { err "Release ${tag} not found"; return 1; }
    if ! { unzip -qo "$d/sm.zip" -d "$d/x" && [ -f "$d/x/addons/sourcemod/plugins/soccer_mod.smx" ]; }; then
        err "Release zip is missing soccer_mod.smx - nothing was changed"; return 1
    fi

    # Plugin (keep a backup of the previous build)
    local plugin="$ADDONS/sourcemod/plugins/soccer_mod.smx"
    [ -f "$plugin" ] && cp -f "$plugin" "$plugin.bak"
    mkdir -p "$ADDONS/sourcemod/plugins"
    cp -f "$d/x/addons/sourcemod/plugins/soccer_mod.smx" "$plugin"
    info "Installed plugin (previous build saved as soccer_mod.smx.bak)"

    # Assets - overwrite with release versions
    local a
    for a in materials models sound; do
        if [ -d "$d/x/$a" ]; then
            mkdir -p "$CSTRIKE/$a"
            cp -rf "$d/x/$a/." "$CSTRIKE/$a/"
            fix_owner "$CSTRIKE/$a"
            info "Updated $a/"
        fi
    done

    # Config - only add new files, never overwrite your settings
    if [ -d "$d/x/cfg/sm_soccermod" ]; then
        mkdir -p "$CSTRIKE/cfg/sm_soccermod"
        cp -rn "$d/x/cfg/sm_soccermod/." "$CSTRIKE/cfg/sm_soccermod/"
        fix_owner "$CSTRIKE/cfg/sm_soccermod"
        info "Added any new cfg/sm_soccermod files (existing ones kept)"
    fi

    if [ $WITH_MAPS -eq 1 ]; then
        info "Downloading maps-${tag}.zip (large)..."
        if fetch "${base}/maps-${tag}.zip" "$d/maps.zip"; then
            mkdir -p "$CSTRIKE/maps"
            unzip -qo "$d/maps.zip" -d "$CSTRIKE/maps"
            fix_owner "$CSTRIKE/maps"
            info "Updated maps/"
        else
            warn "No maps package in ${tag}"
        fi
    fi

    if [ $WITH_SKINS -eq 1 ]; then
        info "Downloading skins-${tag}.zip..."
        if fetch "${base}/skins-${tag}.zip" "$d/skins.zip"; then
            unzip -qo "$d/skins.zip" -d "$CSTRIKE"
            fix_owner "$CSTRIKE/materials" "$CSTRIKE/models"
            info "Updated skins"
        else
            warn "No skins package in ${tag}"
        fi
    fi

    mkdir -p "$ADDONS/sourcemod/data"
    echo "$tag" > "$ADDONS/$SOCCER_MARKER"
    fix_owner "$plugin" "$plugin.bak" "$ADDONS/$SOCCER_MARKER"
    MAPCHANGE_NEEDED=1
}

# Startup: copy engine files from the image only when the image is newer,
# so in-place updates are never rolled back by a container restart.
sync_image() {
    section "Syncing Engine Files From Image"
    local src="$DEFAULTS/addons"
    [ -d "$src" ] || { warn "No image defaults at $src - skipping"; return 0; }

    local img have
    img=$(sm_build "$src"); have=$(sm_build "$ADDONS")
    if [ -n "$img" ] && { [ $FORCE -eq 1 ] || [ -z "$have" ] || [ "$(build_num "$img")" -gt "$(build_num "$have")" ]; }; then
        copy_dirs "$src" sourcemod/bin sourcemod/extensions sourcemod/gamedata || warn "Partial sync - see errors above"
        info "SourceMod ${have:-none} -> ${img}"
    else
        info "SourceMod ${have:-none} (image: ${img:-none}) - kept"
    fi

    img=$(mm_build "$src"); have=$(mm_build "$ADDONS")
    if [ -n "$img" ] && { [ $FORCE -eq 1 ] || [ -z "$have" ] || [ "$(build_num "$img")" -gt "$(build_num "$have")" ]; }; then
        copy_dirs "$src" metamod/bin || warn "Partial sync - see errors above"
        info "MetaMod ${have:-none} -> ${img}"
    else
        info "MetaMod ${have:-none} (image: ${img:-none}) - kept"
    fi

    img=$(ripext_ver "$src"); have=$(ripext_ver "$ADDONS")
    if [ -n "$img" ] && { [ $FORCE -eq 1 ] || version_gt "$img" "$have"; }; then
        local f
        for f in rip.ext.so x64/rip.ext.so; do
            if [ -f "$src/sourcemod/extensions/$f" ]; then
                mkdir -p "$(dirname "$ADDONS/sourcemod/extensions/$f")"
                cp -f "$src/sourcemod/extensions/$f" "$ADDONS/sourcemod/extensions/$f"
            fi
        done
        echo "$img" > "$ADDONS/$RIPEXT_MARKER"
        info "SM-RIPExt ${have:-unknown} -> ${img}"
    else
        info "SM-RIPExt ${have:-unknown} (image: ${img:-none}) - kept"
    fi

    # Gamedata overrides shipped with the image (gamedata/<name>.games/custom/*) - always installed so
    # existing volumes pick up fixes too. Same-named files are replaced; your own custom files are kept.
    local cf rel
    while IFS= read -r cf; do
        rel="${cf#$src/}"
        if ! cmp -s "$cf" "$ADDONS/$rel"; then
            if mkdir -p "$(dirname "$ADDONS/$rel")" && cp -f "$cf" "$ADDONS/$rel"; then
                info "Installed gamedata override: $rel"
            else
                warn "Could not install gamedata override: $rel"
            fi
        fi
    done < <(find "$src/sourcemod/gamedata" -path '*/custom/*' -type f 2>/dev/null)
}

show_status() {
    section "Installed vs Latest"
    local sm mm rip soc
    sm=$(latest_sm_file 2>/dev/null || true); mm=$(latest_mm_file 2>/dev/null || true)
    rip=$(latest_gh_tag "$RIPEXT_REPO" 2>/dev/null || true); soc=$(latest_gh_tag "$SOCCER_REPO" 2>/dev/null || true)
    printf "  %-12s %-22s %-22s %s\n" "Component" "Installed" "Latest" "Image"
    printf "  %-12s %-22s %-22s %s\n" "SourceMod" "$(sm_build "$ADDONS")" "${sm:+${SM_BRANCH}.0.$(file_build "$sm")}" "$(sm_build "$DEFAULTS/addons")"
    printf "  %-12s %-22s %-22s %s\n" "MetaMod" "$(mm_build "$ADDONS")" "${mm:+build $(file_build "$mm")}" "$(mm_build "$DEFAULTS/addons")"
    printf "  %-12s %-22s %-22s %s\n" "SM-RIPExt" "$(ripext_ver "$ADDONS")" "$rip" "$(ripext_ver "$DEFAULTS/addons")"
    printf "  %-12s %-22s %-22s %s\n" "Soccer Mod" "$(soccer_ver)" "$soc" "-"
    echo ""
    echo "  Blank 'Installed' = not tracked yet; run the matching update once to record it."
}

usage() { sed -n '3,25p' "$0" | sed 's/^# \{0,1\}//'; }

# --------------------------------------------
# Main
# --------------------------------------------
CMD=""; ARG=""; rc=0
for a in "$@"; do
    case "$a" in
        --force|-f) FORCE=1 ;;
        --maps)     WITH_MAPS=1 ;;
        --skins)    WITH_SKINS=1 ;;
        -h|--help|help) usage; exit 0 ;;
        *) if [ -z "$CMD" ]; then CMD="$a"; else ARG="$a"; fi ;;
    esac
done

case "$CMD" in
    status)     show_status ;;
    sourcemod|sm) update_sourcemod || rc=1 ;;
    metamod|mm) update_metamod || rc=1 ;;
    ripext)     update_ripext || rc=1 ;;
    soccermod|soccer) update_soccermod "$ARG" || rc=1 ;;
    all)
        update_metamod  || rc=1
        update_sourcemod || rc=1
        update_ripext    || rc=1
        update_soccermod "$ARG" || rc=1
        [ $rc -eq 0 ] || warn "Some updates failed - see errors above"
        ;;
    sync-image) sync_image; exit 0 ;;
    "") usage; exit 1 ;;
    *) err "Unknown command: $CMD"; usage; exit 1 ;;
esac

echo ""
if [ $RESTART_NEEDED -eq 1 ]; then
    warn "Restart the container to load the new MetaMod/SourceMod/extension files."
elif [ $MAPCHANGE_NEEDED -eq 1 ]; then
    info "Soccer Mod loads on the next map change (or: sm plugins reload soccer_mod)."
fi
exit $rc
