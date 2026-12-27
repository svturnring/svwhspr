# svwhspr

**A small add-on over [hyprwhspr](https://github.com/goodroot/hyprwhspr)** (a fork) that adds
two things for **remote REST models** that upstream lacks:

1. **Resampling before upload** — audio is downsampled to a configurable rate
   (`rest_sample_rate`, 16 kHz by default): the file sent to the server is ~3x smaller,
   and long dictations stop hitting provider upload limits (15 MB on Polza, for example).
2. **Silence trimming** (`rest_silence_trim`, on by default) — pauses are cut before upload:
   - `rest_silence_threshold` — acceptable noise level (RMS, 0.01 by default);
   - `rest_silence_max_gap` — the resulting gap at each joined pause (0.3 s by default,
     split evenly: half after the previous phrase, half before the next one);
   - `rest_silence_padding` — silence padding kept around speech (0.2 s).

Fewer Whisper hallucinations on quiet audio ("thank you for watching" etc.)
and fewer billed seconds of silence.

## Installation (a standalone instance, independent of an installed hyprwhspr)

svwhspr is a checkout of this repository plus its own systemd service. No packages
(AUR or otherwise) are used; config, data and runtime files are fully isolated from
an installed hyprwhspr and do not conflict with it.

```bash
git clone https://github.com/svturnring/svwhspr.git ~/dev/apps/svwhspr
mkdir -p ~/.config/systemd/user
cp ~/dev/apps/svwhspr/config/systemd/hyprwhspr.service ~/.config/systemd/user/svwhspr.service
# In the unit, set: ExecStart=<path>/bin/svwhspr,
#   Environment=HYPRWHSPR_ROOT=<path>, Environment=SVWHSPR_NAME=svwhspr
systemctl --user daemon-reload && systemctl --user enable --now svwhspr.service
```

- Manual run (without the service): `~/dev/apps/svwhspr/bin/svwhspr`
- Config: `~/.config/svwhspr/config.json` (a copy of a hyprwhspr config works as-is)
- API key: `~/.local/share/svwhspr/credentials` (copy from `~/.local/share/hyprwhspr/`)
- Other CLI commands: `~/dev/apps/svwhspr/bin/svwhspr <command>` (see below)

## Differences from upstream

Everything else is identical to upstream (the original README follows). To sync:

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
