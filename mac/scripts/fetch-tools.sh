#!/usr/bin/env bash
# Downloads adb and scrcpy-server from the official scrcpy release and checks them against known checksums.
# The server's version must match Scrcpy.version in ScrcpyProtocol.swift.
set -euo pipefail

SCRCPY_VERSION="5.2"
ARCHIVE_SHA256="d17e8898825532316eb8b15fb1cd2a2c23059d621b1d5ff5918469c7b2ecf454"
SERVER_SHA256="24c077cb675b72adfa759e9d46a561585201a999fba172e196de85c71aae7e56"

TOOLS="$(cd "$(dirname "$0")/.." && pwd)/.tools"
NAME="scrcpy-macos-aarch64-v$SCRCPY_VERSION" # its adb is universal, so it runs on Intel Macs too
URL="https://github.com/Genymobile/scrcpy/releases/download/v$SCRCPY_VERSION/$NAME.tar.gz"

sha() { if command -v shasum >/dev/null; then shasum -a 256 "$1"; else sha256sum "$1"; fi | cut -d' ' -f1; }

if [ -f "$TOOLS/scrcpy-server" ] && [ -x "$TOOLS/adb" ] && [ "$(sha "$TOOLS/scrcpy-server")" = "$SERVER_SHA256" ]; then
  exit 0
fi

mkdir -p "$TOOLS"
WORK="$(mktemp -d)"
trap 'status=$?; rm -r "$WORK"; exit $status' EXIT
echo "==> Downloading adb and scrcpy-server ${SCRCPY_VERSION}..."
curl --fail --location --silent --show-error --output "$WORK/scrcpy.tar.gz" "$URL"
if [ "$(sha "$WORK/scrcpy.tar.gz")" != "$ARCHIVE_SHA256" ]; then
  echo "The download doesn't match its expected checksum, so it wasn't used." >&2
  exit 1
fi
tar -xzf "$WORK/scrcpy.tar.gz" -C "$WORK"
install -m 755 "$WORK/$NAME/adb" "$TOOLS/adb"
install -m 644 "$WORK/$NAME/scrcpy-server" "$TOOLS/scrcpy-server"
install -m 644 "$WORK/$NAME/LICENSE" "$TOOLS/scrcpy-LICENSE.txt"
[ "$(sha "$TOOLS/scrcpy-server")" = "$SERVER_SHA256" ]
