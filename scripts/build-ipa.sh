#!/usr/bin/env bash
# Builds an unsigned IPA (SideStore signs it on the device).
# Uses bsdtar when `zip` is missing.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/RideApache"
xtool dev build
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/Payload"
cp -R xtool/RideApache.app "$work/Payload/"
mkdir -p "$root/dist"
rm -f "$root/dist/RideApache.ipa"
if command -v zip >/dev/null; then
  (cd "$work" && zip -qr "$root/dist/RideApache.ipa" Payload)
else
  (cd "$work" && bsdtar --format zip -cf "$root/dist/RideApache.ipa" Payload)
fi
echo "Wrote $root/dist/RideApache.ipa"
