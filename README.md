# gnome-saturation

**Автор:** ajirez

Глобальная насыщенность цвета (saturation) для **GNOME на Wayland с AMD GPU**.

В GNOME 50 убрали X11, а у Wayland нет пользовательского API для насыщенности.
`libvibrant` работает только на X11, `nVibrant` — только если экран подключён к NVIDIA.
На ноутбуках с AMD iGPU (включая ASUS TUF, большинство Ryzen-ноутов без MUX) ничего из готового не работает.

Этот проект внедряет матрицу насыщенности (CTM — Color Transformation Matrix) **прямо
внутрь процесса `gnome-shell`** через `LD_PRELOAD`-хук на `drmModeAtomicCommit`.
Это обходит ограничение DRM master, потому что код работает уже внутри композитора.

## Для каких ноутбуков / ПК это подходит

**Подходит, если выполнены ВСЕ условия:**

- Десктоп **GNOME на Wayland** (GNOME 45+, проверено на GNOME 50).
- Экран ведёт **AMD GPU** (iGPU или дискретка). Это можно проверить так:
  ```bash
  ls -l /sys/class/drm/card*-eDP-1/device/driver 2>/dev/null
  # должно содержать "amdgpu"
  ```
- Драйвер `amdgpu` (стандарт во всех современных дистрибутивах).
- DE — именно GNOME (Mutter). KDE/Hyprland/Sway не поддерживаются — у них своя
  логика композитора, для них есть отдельные тулзы.

**Конкретные примеры подходящих ноутбуков:**

- ASUS TUF Gaming A15 / A17 (Ryzen + AMD Radeon, **без MUX-переключателя**) —
  основная цель. На таких ноутах экран жёстко привязан к AMD iGPU, даже если есть
  NVIDIA dGPU.
- ASUS ROG / Zephyrus / Strix без MUX (Ryzen + AMD iGPU + опциональная NVIDIA).
- Lenovo Legion / IdeaPad с Ryzen и AMD iGPU.
- Любой ноутбук с APU AMD (Ryzen 4000/5000/6000/7000/8000-серии), если экран идёт
  через iGPU.
- Стационарные ПК с видеокартами AMD Radeon (RX 500/5000/6000/7000-серии).
- Steam Deck (там как раз AMD APU + Wayland).

**НЕ подходит:**

- Ноутбуки с **MUX-переключателем в режиме NVIDIA** или чисто NVIDIA-ноуты
  (экран ведёт NVIDIA) — для них смотри [nVibrant](https://github.com/Tar-Minyatur/nvibrant).
- Чисто Intel iGPU (UHD/Iris) — у них другой драйвер, хук не сработает (нужна
  ветка под `i915`, её здесь нет).
- KDE Plasma — в KDE есть свои настройки цвета через `kwin`.
- X11-сессии — там работает `vibrant` / `libvibrant`.

## Зависимости

- `gcc`, `libdrm` с заголовками.
  - Arch: `sudo pacman -S --needed base-devel libdrm`
  - Fedora: `sudo dnf install gcc libdrm-devel`
  - Debian/Ubuntu: `sudo apt install build-essential libdrm-dev`

## Установка

**1. Склонировать репу:**

```bash
git clone https://github.com/<твой-юзер>/gnome-saturation.git
cd gnome-saturation
```

**2. Поставить зависимости** (одна команда из раздела «Зависимости» выше под твой дистрибутив).

**3. Запустить установщик** с нужным значением насыщенности:

```bash
./install.sh 180          # как проценты: 180 = 1.8x
# или
./install.sh 1.8          # десятичная форма тоже работает
```

Шкала значений (в процентах):
- `100` — нейтрально (как без хука).
- `150` — мягкое усиление.
- `180` — заметное усиление (рекомендую начать с этого).
- `200` — максимум полезного.
- `0` — чёрно-белое.

Что делает `install.sh`:
1. Компилирует `libsaturation.c` → `~/.local/lib/libsaturation.so`.
2. Ставит команду `saturation` → `~/.local/bin/saturation`.
3. Создаёт systemd drop-in
   `~/.config/systemd/user/org.gnome.Shell@user.service.d/saturation.conf`
   с правильным путём для **твоего** `$HOME` и выбранным значением.
4. Делает `systemctl --user daemon-reload`.

> Если `~/.local/bin` не в `PATH` — добавь в `~/.bashrc` / `~/.zshrc`:
> `export PATH="$HOME/.local/bin:$PATH"` (для fish: `fish_add_path ~/.local/bin`).

**4. Полный logout и login обратно.** Не Ctrl+Alt+Backspace, не перезапуск Mutter —
именно выйти из сессии GNOME и войти заново (или ребут). Иначе `LD_PRELOAD`
не подхватится gnome-shell.

## Изменить значение в любой момент

После установки доступна команда `saturation`:

```bash
saturation              # показать текущее значение
saturation 100          # нейтрально
saturation 150          # 1.5x
saturation 200          # 2.0x
saturation 0            # ч/б
saturation 1.8          # десятичная форма тоже работает
```

После каждого изменения — **logout и login** (требование `LD_PRELOAD`).

## Проверка, что работает

```bash
journalctl --user -b 0 | grep libsaturation
```

Должно быть видно `init saturation=…`, несколько `inactive, skipping`, один
`ARMED (active)` и `cached 1 active CRTCs`.

## Удалить

```bash
./uninstall.sh
```

## Если после логина чёрный экран

Это бывает, если что-то сломалось в хуке. Восстановление:

1. `Ctrl+Alt+F2` → войти в TTY.
2. `rm -rf ~/.config/systemd/user/org.gnome.Shell@user.service.d/`
3. `reboot`.

Сама `.so` без systemd-конфига ничего не делает.

## Как это работает (коротко)

- `gnome-shell` (Mutter) держит DRM master, поэтому внешние тулзы получают `EACCES`.
- `LD_PRELOAD` подменяет `drmModeAtomicCommit` внутри процесса gnome-shell.
- На каждом коммите хук добавляет CTM blob с матрицей насыщенности к активному CRTC.
- Фильтр `mode_valid && buffer_id != 0` — обязателен: если попытаться навесить CTM на
  неактивный CRTC, ядро вернёт `EINVAL` на каждый flip → чёрный экран.
- `LD_PRELOAD` через `~/.config/environment.d/` **не доходит** до gnome-shell — GDM его срезает.
  Поэтому ставится через systemd drop-in на `org.gnome.Shell@user.service`.

## Лицензия

MIT, © 2026 ajirez. См. файл `LICENSE`.
