# svwhspr

**A small add-on over [hyprwhspr](https://github.com/goodroot/hyprwhspr)** (a fork) that adds
three things for **remote REST models** that upstream lacks:

1. **Resampling before upload** — audio is downsampled to a configurable rate
   (`rest_sample_rate`, 16 kHz by default): the file sent to the server is ~3x smaller,
   and long dictations stop hitting provider upload limits (15 MB on Polza, for example).
2. **Silence trimming** (`rest_silence_trim`, on by default) — pauses are cut before upload:
   - `rest_silence_threshold` — acceptable noise level (RMS, 0.01 by default);
   - `rest_silence_max_gap` — the resulting gap at each joined pause (0.3 s by default,
     split evenly: half after the previous phrase, half before the next one);
   - `rest_silence_padding` — silence padding kept around speech (0.2 s).

3. **Model profiles** — named sets of config overrides (including the backend
   and its settings), so one command switches the model with all of its
   parameters. See "Model profiles" below.

Fewer Whisper hallucinations on quiet audio ("thank you for watching" etc.)
and fewer billed seconds of silence.

## Installation

### 1. System dependencies

The installer creates a Python venv and installs the Python packages into it
(numpy, sounddevice, soundfile, soxr, rich, jsonschema, ...). It does **not**
use sudo and does **not** install system packages. On a minimal system install
these with your package manager first:

| Dependency | Needed for |
|---|---|
| Python 3.11–3.15, `git` | the launcher and its venv |
| PortAudio (`libportaudio2` on Debian/Ubuntu) | microphone capture via sounddevice |
| PipeWire **or** PulseAudio, plus `pactl` | default input source, device names, volume; raw ALSA (`hw:...`) works without a sound server |
| GTK4, PyGObject, pycairo, gtk4-layer-shell | the on-screen mic overlay (`waveform`, `vu_meter`, `pill`) |
| libnotify (`notify-send`) | fallback desktop notifications |
| `wtype` (or `ydotool`), `wl-clipboard` | typing and pasting on Wayland |
| `xclip`, `xdotool`, `xprop` | X11 / XWayland fallback |
| membership in the `input` group | `ydotool` virtual keyboard: `sudo usermod -aG input "$USER"`, then log out and back in |

**Audio:** capture goes through PortAudio (sounddevice) and works with
PipeWire, PulseAudio, or plain ALSA. On a desktop pick one sound server —
PipeWire (recommended) or PulseAudio; they are alternatives, not both.
PipeWire/PulseAudio is what lets svwhspr use the default source and keep
EasyEffects / noise suppression in the chain; a raw ALSA (`hw:...`) device
bypasses the sound server.

Without GTK4 + `gtk4-layer-shell` the overlay is unavailable and svwhspr falls
back to desktop notifications; without a sound server or `wl-clipboard` /
`wtype` / `ydotool` dictation may start but text cannot be delivered.

#### Arch Linux

```bash
sudo pacman -S --needed git python portaudio gtk4 gtk4-layer-shell \
  python-gobject python-cairo pipewire pipewire-pulse wireplumber libpulse \
  libnotify wl-clipboard wtype ydotool xclip xdotool xorg-xprop
sudo usermod -aG input "$USER"   # log out and back in
```

With PulseAudio instead of PipeWire, replace `pipewire pipewire-pulse wireplumber`
with `pulseaudio`.

#### Debian / Ubuntu

```bash
sudo apt install git python3 python3-venv python3-dev build-essential \
  libportaudio2 python3-gi python3-cairo gir1.2-gtk-4.0 \
  gir1.2-gtk4layershell-1.0 pipewire pipewire-pulse wireplumber \
  pulseaudio-utils libnotify-bin wl-clipboard wtype \
  xclip xdotool x11-utils
```

- `gir1.2-gtk4layershell-1.0` is missing on some older releases; without it the
  overlay falls back to notifications.
- apt ships `ydotool` 0.1.x, which svwhspr cannot use (it needs 1.0+). `wtype`
  covers Hyprland/Sway and most Wayland compositors. For GNOME, install
  `ydotool` 1.0.4 from Debian backports or build it from source, then add
  yourself to the `input` group.

#### Fedora

```bash
sudo dnf install git gcc python3-devel python3-pip portaudio \
  python3-gobject python3-cairo gtk4 gtk4-layer-shell \
  pipewire pipewire-pulseaudio wireplumber pulseaudio-utils libnotify \
  wl-clipboard wtype ydotool xclip xdotool xprop
sudo usermod -aG input "$USER"   # log out and back in
```

#### openSUSE

```bash
sudo zypper install git gcc python3-devel python3-pip python3-sounddevice \
  python3-gobject python3-pycairo typelib-1_0-Gtk-4_0 gtk4-layer-shell \
  pipewire pipewire-pulseaudio wireplumber pulseaudio-utils libnotify-tools \
  wl-clipboard wtype ydotool xclip xdotool xprop
sudo usermod -aG input "$USER"   # log out and back in
```

On openSUSE Leap, `gtk4-layer-shell` may be unavailable; on Tumbleweed it is
in a community repository. Without it the overlay falls back to notifications.

### 2. Install svwhspr

One command, like any other tool:

```bash
curl -fsSL https://raw.githubusercontent.com/svturnring/svwhspr/main/scripts/install-svwhspr.sh | bash
```

It fetches the source into `~/.local/share/svwhspr/src`, builds a Python venv
(`~/.local/share/svwhspr/venv`), installs the `svwhspr` launcher into
`~/.local/bin`, installs and starts the user service `svwhspr.service`, and
writes a starter config. Re-run it any time to update.

From a checkout instead of a download:

```bash
git clone https://github.com/svturnring/svwhspr.git && cd svwhspr
scripts/install-svwhspr.sh
```

Options: `--no-service` (files only), `--skip-deps`, `--dir PATH`, `--uninstall`.

### 3. Configure

After installing, set the endpoint and key, then dictate:

```bash
svwhspr config set rest_endpoint_url "https://your-endpoint/v1/audio/transcriptions"
svwhspr config set rest_api_key "YOUR_KEY"   # moved into the credentials store on next start
```

- Config: `~/.config/svwhspr/config.json`
- Credentials: `~/.local/share/svwhspr/credentials`
- Logs: `journalctl --user -u svwhspr.service -f`

Everything lives under its own names (svwhspr), so a system-installed hyprwhspr
is never touched and the two can run side by side.

## Model profiles

Different models take different request parameters (Whisper accepts `context_bias`
and `prompt`; Parakeet does not). Profiles bundle a model with its parameters, so
switching is one command instead of editing several keys:

```json
"active_profile": "whisper",
"profiles": {
  "whisper": {
    "rest_body": { "model": "openai/whisper-large-v3-turbo",
                   "context_bias": ["Nuxt", "opencode"] }
  },
  "parakeet": {
    "rest_body": { "model": "nvidia/parakeet-tdt-0.6b-v3", "context_bias": null }
  },
  "local-turbo": {
    "transcription_backend": "faster-whisper",
    "faster_whisper_model": "large-v3-turbo",
    "faster_whisper_vad_filter": true
  }
}
```

A profile holds ordinary config keys, so it can override anything — the backend
itself (`transcription_backend`) and the settings that backend reads. A profile
only needs the keys its own backend uses: a local profile has no `rest_body`, a
REST profile has no `faster_whisper_*`. Values replace the base value, except
objects (`rest_body`, `rest_headers`, ...), which are merged one level deep.

Manage profiles from the CLI (each change restarts the service):

```bash
svwhspr config profile                 # list profiles and the active one
svwhspr config profile parakeet        # switch
svwhspr config profile --save mine     # save the current configuration as a profile
svwhspr config profile --delete mine   # remove a profile
svwhspr config profile --off           # clear the active profile
```

The base configuration is never overwritten by profile values: `active_profile`
and `profiles` live in the file, and the active profile is applied on top in
memory at load time.

## Differences from upstream

Everything else is identical to upstream. To sync:

```bash
git remote add upstream https://github.com/goodroot/hyprwhspr.git   # once
git pull upstream main
```

Internal names (`hyprwhspr` in code, process names and default paths) are kept on
purpose: it keeps upstream sync cheap. Instance isolation is enabled by the
`SVWHSPR_NAME=svwhspr` variable, which `bin/svwhspr` sets.

---

## Upstream

svwhspr is based on [hyprwhspr](https://github.com/goodroot/hyprwhspr) by
[goodroot](https://github.com/goodroot) — native speech-to-text for Linux.
See the upstream repository for full documentation: local model backends,
waybar/GNOME integrations, all configuration options and general usage.
