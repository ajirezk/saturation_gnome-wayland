# saturation_gnome-wayland

**Author:** ajirezk

Global color saturation control for **GNOME on Wayland with AMD GPU**.

GNOME 50 dropped X11 support, and Wayland has no user-level API for saturation.
`libvibrant` only works on X11; `nVibrant` only works if the screen is driven by NVIDIA.
On laptops with an AMD iGPU (most Ryzen laptops without a MUX switch — ASUS TUF, ROG,
Lenovo Legion, etc.) none of the existing tools work.

This project injects a saturation matrix (CTM — Color Transformation Matrix) **directly
inside the `gnome-shell` process** via an `LD_PRELOAD` hook on `drmModeAtomicCommit`.
This bypasses the DRM master restriction because the code runs inside the compositor itself.

## Supported hardware

**Works if ALL of these are true:**

- Desktop environment: **GNOME on Wayland** (GNOME 45+, tested on GNOME 50).
- The screen is driven by an **AMD GPU** (iGPU or discrete). Check with:
  ```bash
  ls -l /sys/class/drm/card*-eDP-1/device/driver 2>/dev/null
  # the link should resolve to "amdgpu"
  ```
- `amdgpu` kernel driver (default in all modern distributions).
- DE is GNOME (Mutter). KDE / Hyprland / Sway are not supported — they have their own
  compositor logic and dedicated tools.

**Examples of supported laptops / PCs:**

- ASUS TUF Gaming A15 / A17 (Ryzen + AMD Radeon, **no MUX switch**) — primary target.
  On these laptops the screen is hard-wired to the AMD iGPU, even if there is also an
  NVIDIA dGPU.
- ASUS ROG / Zephyrus / Strix without a MUX (Ryzen + AMD iGPU + optional NVIDIA dGPU).
- Lenovo Legion / IdeaPad with Ryzen and AMD iGPU.
- Any laptop with an AMD APU (Ryzen 4000 / 5000 / 6000 / 7000 / 8000 series) where the
  panel is driven by the iGPU.
- Desktops with AMD Radeon GPUs (RX 500 / 5000 / 6000 / 7000 series).
- Steam Deck (AMD APU + Wayland).

**Not supported:**

- Laptops with a MUX switch set to NVIDIA, or pure-NVIDIA laptops where the screen is
  driven by NVIDIA. Use [nVibrant](https://github.com/Tar-Minyatur/nvibrant) instead.
- Pure Intel iGPU (UHD / Iris) — uses a different driver (`i915`); this hook does not
  cover it.
- KDE Plasma — KDE has its own color settings via `kwin`.
- X11 sessions — use `vibrant` / `libvibrant`.

## Dependencies

- `gcc`, `libdrm` headers.
  - Arch: `sudo pacman -S --needed base-devel libdrm`
  - Fedora: `sudo dnf install gcc libdrm-devel`
  - Debian / Ubuntu: `sudo apt install build-essential libdrm-dev`

## Installation

```bash
git clone https://github.com/ajirezk/saturation_gnome-wayland.git
cd saturation_gnome-wayland
chmod +x install.sh uninstall.sh saturation
./install.sh 180
```

> ⚠️ **The `chmod +x` step is required.** Without it the scripts will fail with
> `Permission denied` and **the saturation will not change**. Run all three
> commands above in order.
>
> ⚠️ **Do NOT use `sudo`.** The installer writes to your own `$HOME`
> (`~/.local/bin`, `~/.config/systemd/user/`) and uses `systemctl --user`.
> Running with `sudo` puts everything in `/root` and breaks the whole setup.

The argument is the saturation level as a percentage:

| value | effect                            |
|-------|-----------------------------------|
| `100` | neutral (same as no hook)         |
| `150` | mild boost                        |
| `180` | strong boost (recommended start)  |
| `200` | maximum useful                    |
| `0`   | grayscale                         |

Decimal form (`./install.sh 1.8`) also works.

What `install.sh` does:
1. Compiles `libsaturation.c` → `~/.local/lib/libsaturation.so`.
2. Installs the `saturation` command → `~/.local/bin/saturation`.
3. Creates a systemd drop-in at
   `~/.config/systemd/user/org.gnome.Shell@user.service.d/saturation.conf`
   with the correct path for **your** `$HOME` and the chosen value.
4. Runs `systemctl --user daemon-reload`.

> If `~/.local/bin` is not in your `PATH`, add it:
> - bash / zsh: `export PATH="$HOME/.local/bin:$PATH"` in `~/.bashrc` / `~/.zshrc`
> - fish: `fish_add_path ~/.local/bin`

### After installing — REBOOT the computer

```bash
reboot
```

A full reboot is the most reliable way to apply the change. The `LD_PRELOAD`
hook only attaches to a fresh `gnome-shell` process, and rebooting guarantees
that. (A full GNOME logout / login also works, but reboot is bullet-proof —
just do `reboot`.) Without a reboot the saturation **will not change**.

## Changing the saturation later

Once installed, use the `saturation` command:

```bash
saturation              # show current value
saturation 100          # neutral
saturation 150          # 1.5x
saturation 200          # 2.0x
saturation 0            # grayscale
saturation 1.8          # decimal form also accepted
```

Each change requires a **reboot** to take effect (`reboot` in the terminal).
This is an `LD_PRELOAD` requirement — the hook only re-reads its value when
`gnome-shell` starts fresh.

## Verifying it works

```bash
journalctl --user -b 0 | grep libsaturation
```

You should see lines like `init saturation=…`, a few `inactive, skipping`, one
`ARMED (active)`, and `cached 1 active CRTCs`.

## Uninstall

```bash
./uninstall.sh
```

Removes the `.so`, the `saturation` command, and the systemd drop-in.

## Recovery if you get a black screen after reboot

This shouldn't happen with the current code, but if a future change breaks something:

1. Switch to a TTY: `Ctrl+Alt+F2` and log in.
2. Remove the drop-in: `rm -rf ~/.config/systemd/user/org.gnome.Shell@user.service.d/`
3. `reboot`.

The `.so` file by itself is harmless without the systemd wiring.

## How it works (short version)

- `gnome-shell` (Mutter) holds DRM master, so external tools get `EACCES` when they try
  to set DRM properties.
- `LD_PRELOAD` overrides `drmModeAtomicCommit` from inside the gnome-shell process.
- On every commit, the hook attaches a CTM blob (a saturation matrix) to the active CRTC.
- The filter `mode_valid && buffer_id != 0` is mandatory: attaching CTM to an inactive
  CRTC makes the kernel reject every page flip with `EINVAL` → black screen.
- `LD_PRELOAD` set via `~/.config/environment.d/` does **not** reach gnome-shell — GDM
  strips it. The systemd drop-in on `org.gnome.Shell@user.service` is the only path
  that works.

## License

MIT, © 2026 ajirezk. See `LICENSE`.
