#!/usr/bin/env bash
# Builds a universal (arm64 + x86_64) release and packs the CLI and Icon Notify.app into
# dist/iconotify-<version>-macos.tar.gz with a .sha256 beside it.
# ARCHS="arm64" limits the build, for example to check a package on a machine that cannot cross-compile.
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/iconotify/MainApp.swift)
if [[ -z "$version" ]]; then
    echo "Cannot read the version from Sources/iconotify/MainApp.swift" >&2
    exit 1
fi

read -r -a archs <<< "${ARCHS:-arm64 x86_64}"
slices=()
for arch in "${archs[@]}"; do
    swift build -c release --arch "$arch"
    slices+=(".build/$arch-apple-macosx/release/iconotify")
done

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
root="$stage/iconotify-$version"
mkdir -p "$root"
lipo -create "${slices[@]}" -output "$root/iconotify"
codesign --force -s - "$root/iconotify"

# The CLI builds the app around itself, exactly as `make install` does, here under a throwaway HOME.
HOME="$stage/home" "$root/iconotify" __install-app >/dev/null
mv "$stage/home/Applications/Icon Notify.app" "$root/"

mkdir -p dist
name="iconotify-$version-macos.tar.gz"
COPYFILE_DISABLE=1 tar -czf "dist/$name" -C "$stage" "iconotify-$version"
(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "dist/$name"
lipo -archs "$root/iconotify"
