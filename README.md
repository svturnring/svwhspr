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

3. **Model profiles** — named sets of config overrides (including the backend
   and its settings), so one command switches the model with all of its
   parameters. See "Model profiles" below.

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
