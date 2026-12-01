#!/usr/bin/env bash
# Installs iconotify to ~/.local/bin (or $PREFIX) and Icon Notify.app to ~/Applications, then runs the setup wizard.
#   curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash -s -- --yes
# Piped like this it downloads the latest prebuilt release. Run from a clone it builds from source
# (needs the Xcode command line tools) unless --release is given.
# ICONOTIFY_PACKAGE=<tar.gz path or URL> installs that package instead of the latest release.
# Other arguments go to `iconotify setup`; --yes accepts every default without asking.
# At the end it opens Icon Notify on its setup guide; --no-open skips that for scripted installs.
set -euo pipefail

release_url="https://github.com/abutir/iconotify/releases/latest/download/iconotify-macos.tar.gz"

# Wrapped in a function so a script piped from curl runs only once it has fully arrived.
main() {
    local open_app=1 use_release=0 yes=0 arg
    local args=()
    for arg in "$@"; do
        case "$arg" in
            --no-open)
                open_app=0
                ;;
            --release)
                use_release=1
                ;;
            *)
                if [[ "$arg" == "--yes" ]]; then
                    yes=1
                fi
                args+=("$arg")
                ;;
        esac
    done

    local major
    major=$(sw_vers -productVersion | cut -d. -f1)
    if (( major < 13 )); then
        echo "Icon Notify needs macOS 13 or later." >&2
        exit 1
    fi

    # Piped from curl, stdin is this script: prompts read the terminal, and with no terminal every default is taken.
    local input=/dev/tty
    if ! (: < /dev/tty) 2>/dev/null; then
        input=/dev/null
        if [[ "$yes" == 0 ]]; then
            yes=1
            args+=("--yes")
        fi
    fi

    PREFIX="${PREFIX:-$HOME/.local/bin}"
    local source_dir=""
    if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        source_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
    fi

    if [[ -z "${ICONOTIFY_PACKAGE:-}" && "$use_release" == 0 && -f "$source_dir/Package.swift" ]]; then
        build_from_source "$source_dir"
    else
        install_package "${ICONOTIFY_PACKAGE:-$release_url}"
    fi

    add_to_path "$input" "$yes"
    "$PREFIX/iconotify" setup ${args[@]+"${args[@]}"} < "$input"

    if [[ "$open_app" == 1 ]]; then
        "$PREFIX/iconotify" app
    fi
}

build_from_source() {
    if ! xcode-select -p >/dev/null 2>&1 || ! command -v swift >/dev/null 2>&1; then
        echo "The Xcode command line tools are missing. Install them with:"
        echo "  xcode-select --install"
        echo "then run ./install.sh again, or run ./install.sh --release to install the prebuilt release."
        exit 1
    fi
    make -C "$1" install PREFIX="$PREFIX"
}

install_package() {
    local package="$1" work
    work=$(mktemp -d)
    trap "rm -rf '$work'" EXIT

    local archive="$work/iconotify.tar.gz" expected=""
    if [[ "$package" == http://* || "$package" == https://* ]]; then
        echo "Downloading $package"
        curl -fsSL "$package" -o "$archive"
        expected=$(curl -fsSL "$package.sha256" | awk '{print $1}')
    else
        cp "$package" "$archive"
        if [[ -f "$package.sha256" ]]; then
            expected=$(awk '{print $1}' "$package.sha256")
        fi
    fi

    if [[ -n "$expected" ]]; then
        local actual
        actual=$(shasum -a 256 "$archive" | awk '{print $1}')
        if [[ "$actual" != "$expected" ]]; then
            echo "Checksum mismatch for $package: expected $expected, got $actual" >&2
            exit 1
        fi
    elif [[ "$package" == http://* || "$package" == https://* ]]; then
        echo "No checksum found for $package" >&2
        exit 1
    fi

    tar -xzf "$archive" -C "$work"
    local root
    root=$(find "$work" -mindepth 1 -maxdepth 1 -type d -name 'iconotify-*' | head -n 1)
    if [[ -z "$root" || ! -x "$root/iconotify" || ! -d "$root/Icon Notify.app" ]]; then
        echo "$package does not look like an iconotify package." >&2
        exit 1
    fi
    xattr -dr com.apple.quarantine "$root" 2>/dev/null || true

    local apps="$HOME/Applications"
    mkdir -p "$PREFIX" "$apps"
    install -m 755 "$root/iconotify" "$PREFIX/iconotify"
    rm -rf "$apps/Icon Notify.app" "$apps/iconotify.app"
    ditto "$root/Icon Notify.app" "$apps/Icon Notify.app"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$apps/Icon Notify.app" 2>/dev/null || true
    echo "Installed $PREFIX/iconotify and $apps/Icon Notify.app"
}

add_to_path() {
    local input="$1" yes="$2"
    case ":$PATH:" in
        *":$PREFIX:"*)
            return
            ;;
    esac
    if ! grep -qsF "$PREFIX" "$HOME/.zprofile"; then
        local answer=""
        if [[ "$yes" == 0 ]]; then
            read -r -p "$PREFIX is not on your PATH. Add it to ~/.zprofile? [Y/n] " answer < "$input" || answer=""
        fi
        if [[ -z "$answer" || "$answer" =~ ^[Yy] ]]; then
            printf '\nexport PATH="%s:$PATH"\n' "$PREFIX" >> "$HOME/.zprofile"
            echo "Added to ~/.zprofile. New terminals will find iconotify."
        fi
    fi
    export PATH="$PREFIX:$PATH"
}

main "$@"
