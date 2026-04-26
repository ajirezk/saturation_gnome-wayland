#!/usr/bin/env bash
# Author: ajirez
set -euo pipefail

if [ -t 1 ] && [ "${NO_COLOR:-}" = "" ]; then
    C_R=$'\033[31m'; C_G=$'\033[32m'; C_Y=$'\033[33m'
    C_M=$'\033[35m'; C_C=$'\033[36m'
    C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'; C_RST=$'\033[0m'
else
    C_R=""; C_G=""; C_Y=""; C_M=""; C_C=""; C_BOLD=""; C_DIM=""; C_RST=""
fi

ok()   { printf "  %s✓%s %s\n" "$C_G" "$C_RST" "$1"; }
skip() { printf "  %s·%s %s%s%s\n" "$C_DIM" "$C_RST" "$C_DIM" "$1" "$C_RST"; }

trap 'printf "\n%s%s ✗ Uninstall failed%s at line %d\n\n" "$C_R" "$C_BOLD" "$C_RST" "$LINENO" >&2; exit 1' ERR

printf "\n%s%s┌─────────────────────────────────────────────┐%s\n" "$C_M" "$C_BOLD" "$C_RST"
printf "%s%s│%s   %sgnome-saturation%s — uninstall  by ajirez   %s%s│%s\n" \
    "$C_M" "$C_BOLD" "$C_RST" "$C_BOLD" "$C_RST" "$C_M$C_BOLD" "" "$C_RST"
printf "%s%s└─────────────────────────────────────────────┘%s\n\n" "$C_M" "$C_BOLD" "$C_RST"

removed=0

LIB="$HOME/.local/lib/libsaturation.so"
if [ -e "$LIB" ]; then rm -f "$LIB"; ok "removed $LIB"; removed=1
else                   skip "not present: $LIB"; fi

BIN="$HOME/.local/bin/saturation"
if [ -e "$BIN" ]; then rm -f "$BIN"; ok "removed $BIN"; removed=1
else                   skip "not present: $BIN"; fi

DROP="$HOME/.config/systemd/user/org.gnome.Shell@user.service.d"
if [ -d "$DROP" ]; then rm -rf "$DROP"; ok "removed $DROP"; removed=1
else                    skip "not present: $DROP"; fi

systemctl --user daemon-reload
ok "user systemd reloaded"

trap - ERR

if [ "$removed" -eq 0 ]; then
    printf "\n%s! Nothing to remove%s — gnome-saturation was not installed.\n\n" "$C_Y$C_BOLD" "$C_RST"
else
    printf "\n%s%s ✓ Uninstalled%s — log out and log back in to drop the hook.\n\n" \
        "$C_G" "$C_BOLD" "$C_RST"
fi
