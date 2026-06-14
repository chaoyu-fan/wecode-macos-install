#!/usr/bin/env sh
set -eu

REPO="${WECODE_RELEASE_REPO:-chaoyu-fan/wecode-macos-install}"
RELEASE="${WECODE_RELEASE:-latest}"
ASSET="${WECODE_MACOS_ASSET:-wecode-macos-universal2.tar.gz}"
INSTALL_DIR="${WECODE_INSTALL_DIR:-$HOME/.local/bin}"
NON_INTERACTIVE="${WECODE_NON_INTERACTIVE:-false}"
SKIP_RUN_CHECK="${WECODE_SKIP_RUN_CHECK:-false}"
TMP_DIR=""

usage() {
  cat <<USAGE
Usage: install-macos.sh [--release TAG] [--install-dir DIR]

Environment:
  WECODE_RELEASE       GitHub release tag to install. Default: latest.
  WECODE_RELEASE_REPO  Public GitHub release repo. Default: chaoyu-fan/wecode-macos-install.
  WECODE_INSTALL_DIR   Directory for the wecode executable. Default: ~/.local/bin.
  WECODE_NON_INTERACTIVE Set to 1/true/yes to skip shell rc PATH updates.
USAGE
}

log() { printf '==> %s\n' "$1"; }
warn() { printf 'WARNING: %s\n' "$1" >&2; }
fatal() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

cleanup() {
  if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT INT TERM

while [ "$#" -gt 0 ]; do
  case "$1" in
    --release)
      [ "$#" -ge 2 ] || fatal "--release requires a value"
      RELEASE="$2"
      shift
      ;;
    --install-dir)
      [ "$#" -ge 2 ] || fatal "--install-dir requires a value"
      INSTALL_DIR="$2"
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      fatal "Unknown argument: $1"
      ;;
  esac
  shift
done

command_os() {
  if [ -n "${WECODE_FORCE_OS:-}" ]; then
    printf '%s\n' "$WECODE_FORCE_OS"
  else
    uname -s
  fi
}

command_arch() {
  if [ -n "${WECODE_FORCE_ARCH:-}" ]; then
    printf '%s\n' "$WECODE_FORCE_ARCH"
  else
    uname -m
  fi
}

download_file() {
  url="$1"
  out="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 20 --progress-bar "$url" -o "$out"
  elif command -v wget >/dev/null 2>&1; then
    wget -q --show-progress -O "$out" "$url"
  else
    fatal "curl or wget is required"
  fi
}

file_sha256() {
  path="$1"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$path" | awk '{print tolower($1)}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$path" | awk '{print tolower($1)}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$path" | sed 's/^.*= //' | tr '[:upper:]' '[:lower:]'
  else
    fatal "shasum, sha256sum, or openssl is required"
  fi
}

expected_sha() {
  sums_file="$1"
  asset="$2"
  awk -v asset="$asset" '
    $1 ~ /^[0-9a-fA-F]{64}$/ && (NF == 1 || $2 == asset) {
      print tolower($1)
      found = 1
      exit
    }
    END { if (!found) exit 1 }
  ' "$sums_file" 2>/dev/null || true
}

install_path_block() {
  rc_file="$1"
  marker_begin="# >>> wecode setup >>>"
  marker_end="# <<< wecode setup <<<"
  mkdir -p "$(dirname "$rc_file")"
  touch "$rc_file"
  tmp_rc="$TMP_DIR/rc"
  awk -v begin="$marker_begin" -v end="$marker_end" '
    $0 == begin { skipping = 1; next }
    $0 == end { skipping = 0; next }
    skipping != 1 { print }
  ' "$rc_file" > "$tmp_rc"
  cat >> "$tmp_rc" <<BLOCK
# >>> wecode setup >>>
export PATH="$INSTALL_DIR:\$PATH"
# <<< wecode setup <<<
BLOCK
  mv "$tmp_rc" "$rc_file"
  log "Updated shell rc: $rc_file"
}

choose_shell_rc() {
  case "${SHELL:-}" in
    */zsh) printf '%s\n' "$HOME/.zshrc" ;;
    */bash) printf '%s\n' "$HOME/.bashrc" ;;
    *) printf '%s\n' "$HOME/.profile" ;;
  esac
}

release_download_base() {
  case "$RELEASE" in
    ""|latest)
      printf 'https://github.com/%s/releases/latest/download\n' "$REPO"
      ;;
    *)
      printf 'https://github.com/%s/releases/download/%s\n' "$REPO" "$RELEASE"
      ;;
  esac
}

os="$(command_os)"
arch="$(command_arch)"

[ "$os" = "Darwin" ] || fatal "This installer is for macOS only. Detected: $os/$arch"

case "$arch" in
  arm64|aarch64|x86_64|amd64) ;;
  *) fatal "Unsupported macOS architecture: $arch" ;;
esac

base_url="$(release_download_base)"
archive_url="$base_url/$ASSET"
sums_url="$base_url/$ASSET.sha256"

TMP_DIR="$(mktemp -d)"
archive_path="$TMP_DIR/$ASSET"
sums_path="$TMP_DIR/$ASSET.sha256"
extract_dir="$TMP_DIR/extract"

log "Installing Wecode for macOS/$arch"
log "Downloading $ASSET"
download_file "$archive_url" "$archive_path"

log "Downloading checksum"
download_file "$sums_url" "$sums_path"
expected="$(expected_sha "$sums_path" "$ASSET")"
[ -n "$expected" ] || fatal "Checksum file did not contain a SHA256 for $ASSET"
actual="$(file_sha256 "$archive_path")"
[ "$actual" = "$expected" ] || fatal "Checksum mismatch for $ASSET"
log "Checksum verified"

mkdir -p "$extract_dir"
tar -xzf "$archive_path" -C "$extract_dir"

binary="$(find "$extract_dir" -type f -name wecode-macos-universal2 | head -n 1)"
if [ -z "$binary" ]; then
  binary="$(find "$extract_dir" -type f -name wecode | head -n 1)"
fi
[ -n "$binary" ] || fatal "Archive did not contain a wecode binary"

mkdir -p "$INSTALL_DIR"
if command -v install >/dev/null 2>&1; then
  install -m 0755 "$binary" "$INSTALL_DIR/wecode"
else
  cp "$binary" "$INSTALL_DIR/wecode"
  chmod 0755 "$INSTALL_DIR/wecode"
fi

if command -v xattr >/dev/null 2>&1; then
  xattr -d com.apple.quarantine "$INSTALL_DIR/wecode" >/dev/null 2>&1 || true
fi

log "Installed $INSTALL_DIR/wecode"

case ":${PATH:-}:" in
  *:"$INSTALL_DIR":*) ;;
  *)
    non_interactive_lc="$(printf '%s' "$NON_INTERACTIVE" | tr '[:upper:]' '[:lower:]')"
    if [ "$non_interactive_lc" = "1" ] || [ "$non_interactive_lc" = "true" ] || [ "$non_interactive_lc" = "yes" ]; then
      warn "$INSTALL_DIR is not on PATH. Add it manually."
    else
      install_path_block "$(choose_shell_rc)"
      warn "Open a new terminal or run: export PATH=\"$INSTALL_DIR:\$PATH\""
    fi
    ;;
esac

skip_run_check_lc="$(printf '%s' "$SKIP_RUN_CHECK" | tr '[:upper:]' '[:lower:]')"
if [ "$skip_run_check_lc" != "1" ] && [ "$skip_run_check_lc" != "true" ] && [ "$skip_run_check_lc" != "yes" ]; then
  "$INSTALL_DIR/wecode" --version
fi

log "Done"
