# Wecode macOS Installer

Public macOS installer and release artifacts for the Wecode CLI.

Install on macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/chaoyu-fan/wecode-macos-install/main/install.sh | sh
```

The installer downloads the latest `wecode-macos-universal2.tar.gz` release asset, verifies its SHA256 checksum, installs `wecode` to `~/.local/bin`, and updates the user's shell rc PATH block when needed.
