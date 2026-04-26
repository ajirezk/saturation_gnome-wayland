#!/usr/bin/env bash
# Author: ajirezk
set -euo pipefail

if [ -t 1 ] && [ "${NO_COLOR:-}" = "" ]; then
    C_R=$'\033[31m'; C_G=$'\033[32m'; C_Y=$'\033[33m'
    C_M=$'\033[35m'; C_C=$'\033[36m'
    C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'; C_RST=$'\033[0m'
else
    C_R=""; C_G=""; C_Y=""; C_M=""; C_C=""; C_BOLD=""; C_DIM=""; C_RST=""
fi

TOTAL=4
step()   { printf "\n%s[%d/%d]%s %s%s%s\n" "$C_C$C_BOLD" "$1" "$TOTAL" "$C_RST" "$C_BOLD" "$2" "$C_RST"; }
ok()     { printf "      %s✓%s %s\n" "$C_G"  "$C_RST" "$1"; }
warn()   { printf "      %s!%s %s\n" "$C_Y"  "$C_RST" "$1"; }
err()    { printf "      %s✗%s %s\n" "$C_R"  "$C_RST" "$1" >&2; }
hint()   { printf "        %s%s%s\n" "$C_DIM" "$1" "$C_RST"; }

banner() {
    printf "\n%s%s┌──────────────────────────────────────────────┐%s\n" "$C_M" "$C_BOLD" "$C_RST"
    printf "%s%s│%s   %sgnome-saturation%s — installer  by ajirezk   %s%s│%s\n" \
        "$C_M" "$C_BOLD" "$C_RST" "$C_BOLD" "$C_RST" "$C_M$C_BOLD" "" "$C_RST"
    printf "%s%s└──────────────────────────────────────────────┘%s\n" "$C_M" "$C_BOLD" "$C_RST"
}

spinner() {
    local pid=$1 msg="$2"
    if [ ! -t 1 ]; then
        wait "$pid" 2>/dev/null || return $?
        return 0
    fi
    local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    local i=0
    while kill -0 "$pid" 2>/dev/null; do
        printf "\r      %s%s%s %s" "$C_C" "${frames:$i:1}" "$C_RST" "$msg"
        i=$(( (i+1) % ${#frames} ))
        sleep 0.08
    done
    printf "\r\033[K"
}

fatal() {
    printf "\n%s%s ✗ Installation failed.%s %s\n\n" "$C_R" "$C_BOLD" "$C_RST" "$1" >&2
    exit 1
}
on_err() {
    local lineno=$1
    fatal "Unexpected error at line $lineno. Run with  bash -x ./install.sh  for details."
}
trap 'on_err $LINENO' ERR

banner

# ── parse value ────────────────────────────────────────────────────────────────
SAT_INPUT="${1:-180}"
if [[ "$SAT_INPUT" =~ ^[0-9]+$ ]]; then
    SAT=$(awk -v v="$SAT_INPUT" 'BEGIN { printf "%.3f", v / 100 }')
elif [[ "$SAT_INPUT" =~ ^[0-9]+\.[0-9]+$ ]]; then
    SAT="$SAT_INPUT"
else
    err "invalid saturation value '$SAT_INPUT'"
    hint "use a number like 100, 150, 200 (percent) or 1.8 (decimal)"
    fatal "Bad argument."
fi

# ── paths ──────────────────────────────────────────────────────────────────────
LIB_DIR="$HOME/.local/lib"
LIB_PATH="$LIB_DIR/libsaturation.so"
BIN_DIR="$HOME/.local/bin"
BIN_PATH="$BIN_DIR/saturation"
SERVICE_DIR="$HOME/.config/systemd/user/org.gnome.Shell@user.service.d"
CONF_PATH="$SERVICE_DIR/saturation.conf"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── step 1: dependencies ───────────────────────────────────────────────────────
step 1 "Checking dependencies"

if command -v gcc >/dev/null 2>&1; then
    ok "gcc found ($(gcc -dumpversion))"
else
    err "gcc not found"
    hint "Arch:    sudo pacman -S --needed base-devel"
    hint "Debian:  sudo apt install build-essential"
    hint "Fedora:  sudo dnf install gcc"
    fatal "Missing compiler."
fi

if pkg-config --exists libdrm 2>/dev/null || [ -d /usr/include/libdrm ]; then
    ok "libdrm headers found"
else
    err "libdrm headers not found"
    hint "Arch:    sudo pacman -S libdrm"
    hint "Debian:  sudo apt install libdrm-dev"
    hint "Fedora:  sudo dnf install libdrm-devel"
    fatal "Missing libdrm headers."
fi

# ── step 2: compile ────────────────────────────────────────────────────────────
step 2 "Compiling libsaturation.so"

mkdir -p "$LIB_DIR" "$BIN_DIR" "$SERVICE_DIR"
LOG=$(mktemp)
(
    gcc -O2 -fPIC -shared "$SRC_DIR/libsaturation.c" -o "$LIB_PATH" \
        -I/usr/include/libdrm -ldrm -lpthread -ldl
) >"$LOG" 2>&1 &
SPID=$!
spinner "$SPID" "compiling..." || true
if ! wait "$SPID"; then
    err "gcc failed:"
    sed 's/^/        /' "$LOG" >&2
    rm -f "$LOG"
    fatal "Compilation error — see output above."
fi
rm -f "$LOG"
ok "compiled → $LIB_PATH"

# ── step 3: command + drop-in ──────────────────────────────────────────────────
step 3 "Installing command and systemd drop-in"

install -m 0755 "$SRC_DIR/saturation" "$BIN_PATH"
ok "installed command → $BIN_PATH"

cat > "$CONF_PATH" <<EOF
[Service]
Environment=LD_PRELOAD=$LIB_PATH
Environment=LIBSAT_VALUE=$SAT
Environment=LIBSAT_LOG=1
EOF
ok "wrote drop-in → $CONF_PATH"
ok "saturation value set to ${C_BOLD}${SAT}${C_RST}"

# ── step 4: reload ─────────────────────────────────────────────────────────────
step 4 "Reloading systemd"
systemctl --user daemon-reload
ok "user systemd reloaded"

trap - ERR

# ── done ───────────────────────────────────────────────────────────────────────
case ":$PATH:" in
    *":$BIN_DIR:"*) IN_PATH=1 ;;
    *)              IN_PATH=0 ;;
esac

printf "\n%s%s ✓ Installation complete%s — saturation set to %s%s%s\n\n" \
    "$C_G" "$C_BOLD" "$C_RST" "$C_BOLD" "$SAT" "$C_RST"

printf "%sNext steps:%s\n" "$C_BOLD" "$C_RST"
printf "  • %sReboot the computer (`reboot`)%s to apply.\n" "$C_BOLD" "$C_RST"
printf "  • Change later:   %ssaturation 150%s   (or 100, 200, 0, 1.8…)\n" "$C_C" "$C_RST"
printf "  • Verify:         %sjournalctl --user -b 0 | grep libsaturation%s\n" "$C_DIM" "$C_RST"
printf "  • Remove:         %s./uninstall.sh%s\n\n" "$C_C" "$C_RST"

if [ "$IN_PATH" -eq 0 ]; then
    printf "%s! Note:%s %s%s%s is not in your %sPATH%s. Add it:\n" \
        "$C_Y$C_BOLD" "$C_RST" "$C_BOLD" "$BIN_DIR" "$C_RST" "$C_BOLD" "$C_RST"
    printf "    bash/zsh:  %secho 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.bashrc%s\n" "$C_DIM" "$C_RST"
    printf "    fish:      %sfish_add_path ~/.local/bin%s\n" "$C_DIM" "$C_RST"
    printf "  Or call directly: %s%s%s\n\n" "$C_DIM" "$BIN_PATH" "$C_RST"
fi
