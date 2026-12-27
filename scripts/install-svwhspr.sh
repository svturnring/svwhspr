#!/usr/bin/env bash
#
# svwhspr installer.
#
# One command, like every other tool:
#
#   curl -fsSL https://raw.githubusercontent.com/svturnring/svwhspr/main/scripts/install-svwhspr.sh | bash
#   ...or run it from a checkout: scripts/install-svwhspr.sh
#
# What it does:
#   * fetches the source (clone or update) into $XDG_DATA_HOME/svwhspr/src,
#     or uses the checkout it is run from
#   * creates a Python venv at $XDG_DATA_HOME/svwhspr/venv with the runtime deps
#   * installs a launcher at ~/.local/bin/svwhspr
#   * installs and starts the user service svwhspr.service
#   * writes a starter config (REST + whisper/parakeet profiles) if none exists
#
# Everything lives under its own names (svwhspr), so an installed hyprwhspr is
# never touched. Idempotent: run it again to update.
#
# Options: --uninstall, --no-service (install files only), --dir PATH, --help

set -euo pipefail

REPO_URL="${SVWHSPR_REPO_URL:-https://github.com/svturnring/svwhspr.git}"
BRANCH="${SVWHSPR_BRANCH:-main}"
APP_NAME="svwhspr"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
SRC_DIR="$DATA_HOME/$APP_NAME/src"
VENV_DIR="$DATA_HOME/$APP_NAME/venv"
BIN_DIR="$HOME/.local/bin"
LAUNCHER="$BIN_DIR/$APP_NAME"
UNIT_DIR="$CONFIG_HOME/systemd/user"
UNIT="$UNIT_DIR/$APP_NAME.service"
CONFIG_DIR="$CONFIG_HOME/$APP_NAME"

MODE="install"
USE_SERVICE=1
SKIP_DEPS=0
SOURCE_DIR=""

usage() {
    sed -n '3,25p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall) MODE="uninstall" ;;
        --no-service) USE_SERVICE=0 ;;
        --skip-deps) SKIP_DEPS=1 ;;
        --dir) shift; SOURCE_DIR="${1:-}" ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- uninstall ---
if [ "$MODE" = uninstall ]; then
    say "Stopping and removing the service"
    systemctl --user disable --now "$APP_NAME.service" 2>/dev/null || true
    rm -f "$UNIT" "$LAUNCHER"
    systemctl --user daemon-reload 2>/dev/null || true
    say "Removed: $UNIT, $LAUNCHER"
    echo "Kept (delete by hand if you want): $SRC_DIR, $VENV_DIR, $CONFIG_DIR,"
    echo "  and credentials in $DATA_HOME/$APP_NAME/credentials"
    exit 0
fi

# ------------------------------------------------------------------- python ---
say "Looking for a supported Python (3.11-3.15)"
PYTHON=""
for candidate in python3 python3.13 python3.12 python3.11 python; do
    command -v "$candidate" >/dev/null 2>&1 || continue
    if "$candidate" -c 'import sys; raise SystemExit(0 if (3, 11) <= sys.version_info[:2] <= (3, 15) else 1)' 2>/dev/null; then
        PYTHON="$(command -v "$candidate")"
        break
    fi
done
[ -n "$PYTHON" ] || die "No Python 3.11-3.15 found. Install one (e.g. pacman -S python)."
echo "    using $PYTHON"

# ------------------------------------------------------------------- source ---
if [ -n "$SOURCE_DIR" ]; then
    SRC_DIR="$(cd "$SOURCE_DIR" && pwd)"
    say "Using the given source directory: $SRC_DIR"
elif [ -f "$(dirname "$0")/../bin/hyprwhspr" ]; then
    SRC_DIR="$(cd "$(dirname "$0")/.." && pwd)"
    say "Installing from this checkout: $SRC_DIR"
else
    if [ -d "$SRC_DIR/.git" ]; then
        say "Updating source in $SRC_DIR"
        git -C "$SRC_DIR" pull --ff-only origin "$BRANCH"
    else
        say "Cloning into $SRC_DIR"
        mkdir -p "$(dirname "$SRC_DIR")"
        git clone --branch "$BRANCH" "$REPO_URL" "$SRC_DIR"
    fi
fi
[ -x "$SRC_DIR/bin/hyprwhspr" ] || [ -x "$SRC_DIR/bin/svwhspr" ] \
    || die "Not an svwhspr checkout: $SRC_DIR"

# --------------------------------------------------------------------- venv ---
say "Preparing the Python environment at $VENV_DIR"
if [ "$SKIP_DEPS" = 1 ]; then
    warn "Skipping the venv and dependencies (--skip-deps); dictation will not run yet"
else
    mkdir -p "$DATA_HOME/$APP_NAME"
    if [ ! -x "$VENV_DIR/bin/python" ]; then
        # --system-site-packages so the mic-osd overlay can use the distro's
        # python-gobject/pycairo; a plain venv would hide them and silently
        # downgrade the OSD to notifications.
        "$PYTHON" -m venv --system-site-packages "$VENV_DIR"
    fi
    # Repair a venv created without that flag (e.g. by an older installer).
    if grep -qs '^include-system-site-packages = false' "$VENV_DIR/pyvenv.cfg"; then
        sed -i 's/^include-system-site-packages = false/include-system-site-packages = true/' "$VENV_DIR/pyvenv.cfg"
    fi
    "$VENV_DIR/bin/python" -m pip install --quiet --upgrade pip
    say "Installing dependencies (this can take a minute)"
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$SRC_DIR/requirements.txt"
    "$VENV_DIR/bin/python" -m pip install --quiet requests
fi

# ----------------------------------------------------------------- launcher ---
say "Installing the launcher at $LAUNCHER"
mkdir -p "$BIN_DIR"
cat > "$LAUNCHER" <<EOF
#!/usr/bin/env bash
# svwhspr launcher (generated by scripts/install-svwhspr.sh)
export SVWHSPR_NAME=$APP_NAME
export HYPRWHSPR_ROOT="$SRC_DIR"
exec "$SRC_DIR/bin/hyprwhspr" "\$@"
EOF
chmod +x "$LAUNCHER"

case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) warn "$BIN_DIR is not in PATH; add it to use the 'svwhspr' command." ;;
esac

# ------------------------------------------------------------------- config ---
if [ ! -f "$CONFIG_DIR/config.json" ]; then
    say "Writing a starter config at $CONFIG_DIR/config.json"
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/config.json" <<'EOF'
{
  "$schema": "https://raw.githubusercontent.com/svturnring/svwhspr/main/share/config.schema.json",
  "transcription_backend": "rest-api",
  "rest_api_provider": "custom",
  "language": "ru",
  "active_profile": "whisper",
  "profiles": {
    "whisper": {
      "rest_body": { "model": "openai/whisper-large-v3-turbo" }
    },
    "parakeet": {
      "rest_body": { "model": "nvidia/parakeet-tdt-0.6b-v3" }
    }
  }
}
EOF
    echo "    Set rest_endpoint_url and store your API key before first use:"
    echo "      $LAUNCHER config set rest_endpoint_url \"https://...\""
else
    say "Keeping the existing config at $CONFIG_DIR/config.json"
fi

# ------------------------------------------------------------------- service ---
if [ "$USE_SERVICE" = 1 ]; then
    if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
        say "Installing the user service $UNIT"
        mkdir -p "$UNIT_DIR"
        cat > "$UNIT" <<EOF
[Unit]
Description=svwhspr stt
PartOf=graphical-session.target
After=graphical-session.target

After=pipewire.service
Wants=pipewire.service

[Service]
Type=simple
ExecStartPre=/bin/bash -lc 'for i in \$(seq 1 60); do if [ -n "\$WAYLAND_DISPLAY" ]; then case "\$WAYLAND_DISPLAY" in /*) wayland_socket="\$WAYLAND_DISPLAY" ;; *) wayland_socket="\${XDG_RUNTIME_DIR}/\${WAYLAND_DISPLAY}" ;; esac; [ -S "\$wayland_socket" ] && exit 0; fi; [ -n "\$DISPLAY" ] && exit 0; if [ -n "\$XDG_RUNTIME_DIR" ]; then for wayland_socket in "\${XDG_RUNTIME_DIR}"/wayland-*; do [ -S "\$wayland_socket" ] && exit 0; done; fi; sleep 0.25; done; echo "No usable Wayland socket or X11 DISPLAY found"; exit 1'
ExecStart=$LAUNCHER
Environment=SVWHSPR_NAME=$APP_NAME
Environment=HYPRWHSPR_ROOT=$SRC_DIR
Environment=PYTHONUNBUFFERED=1
Restart=on-failure
RestartSec=2
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=graphical-session.target
EOF
        systemctl --user daemon-reload
        systemctl --user enable --now "$APP_NAME.service"
        say "Service is running. Logs: journalctl --user -u $APP_NAME.service -f"
    else
        warn "systemd user session unavailable; skipping the service."
        echo "    Run it manually with: $LAUNCHER"
    fi
else
    say "Skipping the service (--no-service). Run it with: $LAUNCHER"
fi

say "Done."
cat <<EOF

Next steps
  1. Configure the endpoint and key:
       $LAUNCHER config set rest_endpoint_url "https://your-endpoint/v1/audio/transcriptions"
       $LAUNCHER config set rest_api_key "YOUR_KEY"   # moved into the store on next start
  2. Dictate with the shortcut in the config (default: SUPER+ALT+D).
  3. Switch models anytime:  $LAUNCHER config profile parakeet
EOF
