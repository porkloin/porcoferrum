#!/bin/sh
# Run in macOS: downloads the porcoferrum package and installs it with the Asahi Linux installer.
set -eu

release=https://github.com/porkloin/porcoferrum/releases/download/apple-installer
asahi=https://cdn.asahilinux.org/installer

# In a function, so a partial download of this script doesn't run.
main() {
    [ -e /System ] || { echo "Run this in macOS." >&2; exit 1; }
    # Piped into sh, stdin is this script, but the installer asks questions.
    exec </dev/tty

    tmp="$(mktemp -d /tmp/porcoferrum-install.XXXXXX)"
    cd "$tmp"
    echo "Downloading porcoferrum..."
    curl -fsSL -O "$release/SHA256SUMS"
    awk '{ print $2 }' SHA256SUMS > files
    while read -r f; do
        curl -fL --retry 3 -O "$release/$f"
    done < files
    shasum -a 256 -c SHA256SUMS
    mkdir os
    for part in porcoferrum.zip.*; do
        cat "$part" >> os/porcoferrum.zip
        rm "$part"
    done

    version="$(curl -fsSL "$asahi/latest")"
    echo "Downloading Asahi Linux installer $version..."
    curl -fL -o installer.tar.gz "$asahi/installer-$version.tar.gz"
    tar xf installer.tar.gz

    # REPORT is left unset so these installs aren't counted in Asahi's statistics.
    export REPO_BASE="$tmp" VERSION_FLAG="$asahi/latest" INSTALLER_BASE="$asahi"
    export LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8
    exec caffeinate -dis sudo -E ./install.sh "$@"
}

main "$@"
