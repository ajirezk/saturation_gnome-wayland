#!/usr/bin/env bash
# Author: ajirez
set -euo pipefail

rm -f "$HOME/.local/lib/libsaturation.so"
rm -f "$HOME/.local/bin/saturation"
rm -rf "$HOME/.config/systemd/user/org.gnome.Shell@user.service.d"
systemctl --user daemon-reload

echo "Removed. Log out and log back in to drop the saturation hook."
