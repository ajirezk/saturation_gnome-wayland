#!/usr/bin/env bash
# Author: ajirez
set -euo pipefail

SAT_INPUT="${1:-180}"

if [[ "$SAT_INPUT" =~ ^[0-9]+$ ]]; then
    SAT=$(awk -v v="$SAT_INPUT" 'BEGIN { printf "%.3f", v / 100 }')
elif [[ "$SAT_INPUT" =~ ^[0-9]+\.[0-9]+$ ]]; then
    SAT="$SAT_INPUT"
else
    echo "ERROR: invalid saturation value '$SAT_INPUT' (use 100, 150, 200, or 1.8)" >&2
    exit 1
fi

LIB_DIR="$HOME/.local/lib"
LIB_PATH="$LIB_DIR/libsaturation.so"
BIN_DIR="$HOME/.local/bin"
BIN_PATH="$BIN_DIR/saturation"
SERVICE_DIR="$HOME/.config/systemd/user/org.gnome.Shell@user.service.d"
CONF_PATH="$SERVICE_DIR/saturation.conf"

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v gcc >/dev/null 2>&1; then
    echo "ERROR: gcc not found. Install base-devel / build-essential first." >&2
    exit 1
fi
if ! pkg-config --exists libdrm 2>/dev/null && [ ! -d /usr/include/libdrm ]; then
    echo "ERROR: libdrm headers not found. Install libdrm (and -dev on Debian/Ubuntu)." >&2
    exit 1
fi

mkdir -p "$LIB_DIR" "$BIN_DIR" "$SERVICE_DIR"

echo ">> compiling libsaturation.so (saturation=$SAT)"
gcc -O2 -fPIC -shared "$SRC_DIR/libsaturation.c" -o "$LIB_PATH" \
    -I/usr/include/libdrm -ldrm -lpthread -ldl

echo ">> installing 'saturation' command to $BIN_PATH"
install -m 0755 "$SRC_DIR/saturation" "$BIN_PATH"

echo ">> writing $CONF_PATH"
cat > "$CONF_PATH" <<EOF
[Service]
Environment=LD_PRELOAD=$LIB_PATH
Environment=LIBSAT_VALUE=$SAT
Environment=LIBSAT_LOG=1
EOF

systemctl --user daemon-reload

case ":$PATH:" in
    *":$BIN_DIR:"*) IN_PATH=1 ;;
    *)              IN_PATH=0 ;;
esac

cat <<EOF

OK. Saturation set to $SAT.

To apply: log out and log back in (full GNOME session restart).
To change later:  saturation 150   (or 200, 100, 0, etc.)
To verify after login:  journalctl --user -b 0 | grep libsaturation
To remove everything:   ./uninstall.sh
EOF

if [ "$IN_PATH" -eq 0 ]; then
    cat <<EOF

NOTE: $BIN_DIR is not in your PATH. Add this to ~/.bashrc / ~/.zshrc / fish config:
    export PATH="\$HOME/.local/bin:\$PATH"
Or call the command via its full path: $BIN_PATH
EOF
fi
