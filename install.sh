#!/bin/sh
# Installs gush from GitHub Releases, verifying the download's SHA-256.
#
#   curl -fsSL https://raw.githubusercontent.com/Grandbusta/gush/main/install.sh | sh
#
# GUSH_VERSION=0.1.0 picks a version (default: the latest release).
# GUSH_INSTALL=/some/dir installs somewhere else (default: ~/.gush/bin).
set -eu

repo="Grandbusta/gush"
dir="${GUSH_INSTALL:-$HOME/.gush/bin}"

case "$(uname -sm)" in
  "Darwin arm64") target=macos-arm64 ;;
  "Linux x86_64") target=linux-x64 ;;
  "Linux aarch64" | "Linux arm64") target=linux-arm64 ;;
  *) echo "gush: no prebuilt binary for $(uname -sm) (macOS arm64, Linux x64 and Linux arm64 are supported)" >&2; exit 1 ;;
esac

if [ -n "${GUSH_VERSION:-}" ]; then
  version="${GUSH_VERSION#v}"
else
  # The latest release's tag, from the redirect of /releases/latest.
  url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$repo/releases/latest")"
  version="${url##*/v}"
  case "$version" in
    "" | */*) echo "gush: couldn't find the latest release" >&2; exit 1 ;;
  esac
fi

archive="gush-$version-$target.tar.gz"
base="https://github.com/$repo/releases/download/v$version"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "Downloading gush $version for $target..."
if ! curl -fsSL "$base/$archive" -o "$tmp/$archive"; then
  echo "gush: release $version has no $target binary yet (it may still be building); try again later, or set GUSH_VERSION to an earlier release" >&2
  exit 1
fi
curl -fsSL "$base/SHA256SUMS.txt" -o "$tmp/SHA256SUMS.txt"

expected="$(grep " $archive\$" "$tmp/SHA256SUMS.txt" | cut -d' ' -f1)"
if command -v sha256sum >/dev/null 2>&1; then
  actual="$(sha256sum "$tmp/$archive" | cut -d' ' -f1)"
else
  actual="$(shasum -a 256 "$tmp/$archive" | cut -d' ' -f1)"
fi
if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
  echo "gush: checksum mismatch for $archive; not installing" >&2
  exit 1
fi

tar -xzf "$tmp/$archive" -C "$tmp"
mkdir -p "$dir"
mv "$tmp/gush" "$dir/gush"
chmod +x "$dir/gush"
echo "Installed $("$dir/gush" --version) to $dir/gush"

case ":$PATH:" in
  *":$dir:"*) ;;
  *) echo "Add it to your PATH:  export PATH=\"$dir:\$PATH\"" ;;
esac
