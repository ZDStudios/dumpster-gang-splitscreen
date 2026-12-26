#!/usr/bin/env bash
# Installer for the Dumpster Gang split-screen mod on Linux and Steam Deck (game running through Proton).
#   bash install.sh                 menu
#   bash install.sh --install | --uninstall | --settings   [--dir "<Dumpster Gang folder>"]
# Needs no root and does not use the internet.
set -u

APPID=2870790
EXE=RaccoonGame-Win64-Shipping.exe
MODREL=ue4ss/Mods/SplitScreen
RECORD=installed-files.txt
REGKEY='[Software\\Wine\\AppDefaults\\RaccoonGame-Win64-Shipping.exe\\DllOverrides]'
REGVAL='"dwmapi"="native,builtin"'
LAUNCH='WINEDLLOVERRIDES="dwmapi=n,b" %command%'
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILES="$HERE/files"
TITLE="Dumpster Gang Split-Screen"

# ---------------------------------------------------------------- messages: window when there is no terminal
gui=
if [ ! -t 0 ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    if command -v kdialog >/dev/null; then gui=kdialog; elif command -v zenity >/dev/null; then gui=zenity; fi
fi
say() {
    printf '%s\n' "$1"
    case $gui in
        kdialog) kdialog --title "$TITLE" --msgbox "$1" ;;
        zenity) zenity --info --no-markup --title="$TITLE" --width=460 --text="$1" ;;
    esac
}
die() {
    printf 'ERROR: %s\n' "$1" >&2
    case $gui in
        kdialog) kdialog --title "$TITLE" --error "$1" ;;
        zenity) zenity --error --no-markup --title="$TITLE" --width=460 --text="$1" ;;
    esac
    exit 1
}

# ---------------------------------------------------------------- find the game
is_game() { [ -n "$1" ] && [ -f "$1/RaccoonGame/Binaries/Win64/$EXE" ]; }

libraries() {   # every Steam library folder, one per line
    local s
    for s in "$HOME/.local/share/Steam" "$HOME/.steam/steam" "$HOME/.steam/root" "$HOME/.steam/debian-installation" \
             "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam" "$HOME/snap/steam/common/.local/share/Steam"; do
        [ -d "$s/steamapps" ] || continue
        printf '%s\n' "$s"
        [ -f "$s/steamapps/libraryfolders.vdf" ] && sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)".*$/\1/p' "$s/steamapps/libraryfolders.vdf"
    done
}
find_game() {
    local lib dir acf
    while IFS= read -r lib; do
        dir="Dumpster Gang"; acf="$lib/steamapps/appmanifest_$APPID.acf"
        [ -f "$acf" ] && dir="$(sed -n 's/^[[:space:]]*"installdir"[[:space:]]*"\(.*\)".*$/\1/p' "$acf" | head -n1)"
        if is_game "$lib/steamapps/common/$dir"; then printf '%s\n' "$lib/steamapps/common/$dir"; return; fi
    done < <(libraries)
}
find_prefix() {   # the game's own Proton folder; it exists once the game has been started
    local lib
    while IFS= read -r lib; do
        if [ -f "$lib/steamapps/compatdata/$APPID/pfx/user.reg" ]; then printf '%s\n' "$lib/steamapps/compatdata/$APPID/pfx"; return; fi
    done < <(printf '%s\n' "$(dirname "$(dirname "$(dirname "$GAME")")")"; libraries)
}
running() {   # the game, or Proton still closing down: it would overwrite the setting we add
    local p
    for p in /proc/[0-9]*; do
        [ -O "$p" ] || continue
        tr '\0' ' ' 2>/dev/null <"$p/cmdline" | grep -Eqi 'wineserver|\.exe' || continue
        if tr '\0' '\n' 2>/dev/null <"$p/environ" | grep -Eq "^(WINEPREFIX|STEAM_COMPAT_DATA_PATH)=.*/compatdata/$APPID(/|\$)"; then return 0; fi
    done
    return 1
}

# ---------------------------------------------------------------- Proton settings
reg_remove() {   # drop our section from user.reg, unless something else was added to it
    awk '
        BEGIN { k = ENVIRON["DSS_KEY"]; v = ENVIRON["DSS_VAL"] }
        function flush() { if (sec != "" && other) printf "%s", sec; sec = ""; other = 0 }
        /^\[/ { flush(); inside = index($0, k) == 1 }
        inside { line = $0; sub(/\r$/, "", line); if (line == v) next
                 sec = sec $0 "\n"; if (line != "" && line !~ /^[[#]/) other = 1; next }
        { print }
        END { flush() }'
}
export DSS_KEY="$REGKEY" DSS_VAL="$REGVAL"
set_override() {   # $1 = prefix, $2 = add | remove
    local reg="$1/user.reg" tmp
    tmp="$(mktemp "$1/user.reg.XXXXXX")" || return 1
    if ! cp -p "$reg" "$tmp" || ! reg_remove <"$reg" >"$tmp"; then rm -f "$tmp"; return 1; fi
    if [ "$2" = add ]; then
        if grep -qF "$REGKEY" "$tmp"; then   # someone else's section for this game: add our line under its header
            awk '{ print } index($0, ENVIRON["DSS_KEY"]) == 1 { print ENVIRON["DSS_VAL"] }' "$tmp" >"$tmp.2" && cat "$tmp.2" >"$tmp"; rm -f "$tmp.2"
        else
            printf '\n%s %s\n%s\n' "$REGKEY" "$(date +%s)" "$REGVAL" >>"$tmp"
        fi
    fi
    if cmp -s "$tmp" "$reg"; then rm -f "$tmp"; return 0; fi
    [ -s "$tmp" ] && mv -f "$tmp" "$reg"
}
ini_path() { printf '%s\n' "$1/drive_c/users/steamuser/AppData/Local/RaccoonGame/Saved/Config/Windows/Input.ini"; }

# ---------------------------------------------------------------- install and uninstall
paths() {
    BIN="$GAME/RaccoonGame/Binaries/Win64"
    # UE4SS is normally in Win64/ue4ss; older setups keep it directly in Win64
    if [ -f "$BIN/UE4SS.dll" ] && [ ! -f "$BIN/ue4ss/UE4SS.dll" ]; then MOD="$BIN/Mods/SplitScreen"; else MOD="$BIN/$MODREL"; fi
}
has_loader() { [ -f "$BIN/ue4ss/UE4SS.dll" ] || [ -f "$BIN/UE4SS.dll" ]; }
is_installed() { [ -f "$MOD/Scripts/main.lua" ]; }
ours() { [ -f "$MOD/$RECORD" ] && tr -d '\r' <"$MOD/$RECORD" | tr '\\' '/' | sed '/^$/d'; }   # the Windows installer writes the same list

do_install() {
    local keep= kept= rel to list prefix ini msg
    [ -f "$FILES/dwmapi.dll" ] || die "The mod files are missing. Extract the whole download first, then run install.sh from the extracted folder."
    running && die "Close Dumpster Gang first, wait a few seconds, then try again."
    list="$(ours)"
    if has_loader; then [ -z "$list" ] && keep=1
    elif [ -f "$BIN/dwmapi.dll" ]; then die "The game folder already has a dwmapi.dll from another mod, so nothing was installed. Remove that mod first, then try again."; fi

    while IFS= read -r rel; do
        case $rel in
            "$MODREL"/*)
                to="$MOD/${rel#"$MODREL"/}"
                if [ "$rel" = "$MODREL/config.lua" ] && [ -f "$to" ]; then kept=1; continue; fi ;;
            *)
                [ -n "$keep" ] && continue
                to="$BIN/$rel"
                case $rel in *mods.txt|*.ini) [ -f "$to" ] && continue ;; esac   # may hold the player's own changes
                list="$list"$'\n'"$rel" ;;
        esac
        mkdir -p "$(dirname "$to")" && cp -f "$FILES/$rel" "$to" || die "Could not write to $to"
    done < <(cd "$FILES" && find . -type f | sed 's|^\./||' | sort)
    printf '%s\n' "$list" | sed '/^$/d' | sort -u >"$MOD/$RECORD" || die "Could not write to $MOD"

    prefix="$(find_prefix)"
    if [ -n "$prefix" ] && set_override "$prefix" add; then
        ini="$(ini_path "$prefix")"
        mkdir -p "$(dirname "$ini")"
        grep -qi DeviceMappingPolicy "$ini" 2>/dev/null || printf '\n[InputPlatformSettings_Windows InputPlatformSettings]\ninput.DeviceMappingPolicy=1\n' >>"$ini"
        msg="Installed. Start the game and choose Play, Play With Friends, Local Multiplayer."
    else
        msg="The mod files are installed, but there is one more step, because the game has not been started on this computer yet:

Start Dumpster Gang once from Steam, close it, then run this installer again.

Or set this as the game's launch option in Steam:
$LAUNCH"
    fi
    [ -n "$kept" ] && msg="$msg
Your control settings were kept."
    [ -n "$keep" ] && msg="$msg
Your existing UE4SS mod loader was kept. If split-screen does not start, update UE4SS to a version that supports Unreal Engine 5.8."
    say "$msg"
}

do_uninstall() {
    local list mods others= rel prefix ini note= d
    running && die "Close Dumpster Gang first, wait a few seconds, then try again."
    is_installed || die "The split-screen mod is not installed in this game folder."
    list="$(ours)"; mods="$(dirname "$MOD")"
    rm -rf -- "${MOD:?}"
    for d in "$mods"/*/; do [ -d "$d" ] && [ "$(basename "$d")" != shared ] && others=1; done
    [ -f "$mods/mods.txt" ] && grep -q '[^[:space:]]' "$mods/mods.txt" && others=1
    if [ -n "$list" ] && [ -z "$others" ]; then
        while IFS= read -r rel; do
            case $rel in /*|*..*) continue ;; esac
            rm -f -- "$BIN/$rel"
        done < <(printf '%s\nue4ss/UE4SS.log\n' "$list")
        [ -d "$BIN/ue4ss" ] && find "$BIN/ue4ss" -depth -type d -empty -delete
    elif has_loader; then
        note=" The UE4SS mod loader was left in place because $([ -n "$others" ] && echo "other mods use it" || echo "this installer did not add it")."
    fi
    prefix="$(find_prefix)"
    if [ -n "$prefix" ] && ! has_loader; then   # another mod may still need these
        set_override "$prefix" remove
        ini="$(ini_path "$prefix")"
        if [ -f "$ini" ]; then
            tr -d '\r' <"$ini" | sed '/^\[InputPlatformSettings_Windows InputPlatformSettings\]$/{N;/\ninput\.DeviceMappingPolicy=1$/d}' >"$ini.new"
            if grep -q '[^[:space:]]' "$ini.new"; then cat "$ini.new" >"$ini"; else rm -f "$ini"; fi
            rm -f "$ini.new"
        fi
    fi
    say "Uninstalled.$note If you added a launch option for this mod in Steam, you can remove it."
}

do_settings() {
    is_installed || die "Install the mod first."
    printf 'Control settings: %s\n' "$MOD/config.lua"
    if [ -t 0 ] && [ -n "${EDITOR:-}" ]; then $EDITOR "$MOD/config.lua"
    elif [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        for e in kate kwrite gnome-text-editor gedit xed mousepad; do command -v $e >/dev/null && { $e "$MOD/config.lua" >/dev/null 2>&1 & return; }; done
        xdg-open "$MOD/config.lua" >/dev/null 2>&1 || say "Open this file in a text editor: $MOD/config.lua"
    elif command -v nano >/dev/null; then nano "$MOD/config.lua"; fi
}

# ---------------------------------------------------------------- start
action= GAME=
while [ $# -gt 0 ]; do
    case $1 in
        --install|--uninstall|--settings) action=${1#--} ;;
        --dir) [ $# -gt 1 ] || die "--dir needs a folder"; GAME="${2%/}"; shift ;;
        -h|--help) sed -n '2,5s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) die "Unknown option: $1" ;;
    esac
    shift
done
[ "$(id -u)" = 0 ] && die "Run this as your normal user, not as root."
[ -n "$GAME" ] || GAME="$(find_game)"
if [ -z "$GAME" ]; then
    case $gui in
        kdialog) GAME="$(kdialog --title "Choose the Dumpster Gang folder" --getexistingdirectory "$HOME")" ;;
        zenity) GAME="$(zenity --file-selection --directory --title="Choose the Dumpster Gang folder")" ;;
        *) [ -t 0 ] && read -rp "Dumpster Gang was not found. Type the path to its folder: " GAME ;;
    esac
fi
is_game "$GAME" || die "Dumpster Gang was not found. Install it in Steam first, or run: bash install.sh --dir \"/path/to/Dumpster Gang\""
GAME="$(cd "$GAME" && pwd)"
paths

if [ -z "$action" ]; then
    if ! is_installed; then action=install
    elif [ "$gui" = kdialog ]; then
        action="$(kdialog --title "$TITLE" --menu "The mod is installed." install "Install again or update" settings "Open control settings" uninstall "Uninstall")" || exit 0
    elif [ "$gui" = zenity ]; then
        action="$(zenity --list --title="$TITLE" --text="The mod is installed." --width=460 --height=260 --hide-column=1 --column=id --column="Choose" install "Install again or update" settings "Open control settings" uninstall "Uninstall")" || exit 0
    elif [ -t 0 ]; then
        printf 'The mod is installed.\n  1) Install again or update\n  2) Open control settings\n  3) Uninstall\n'
        read -rp "Choose 1, 2 or 3: " n
        case $n in 1) action=install ;; 2) action=settings ;; 3) action=uninstall ;; *) exit 0 ;; esac
    else action=install; fi
fi
case $action in
    install) do_install ;;
    uninstall) do_uninstall ;;
    settings) do_settings ;;
esac
