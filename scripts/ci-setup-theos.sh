#!/usr/bin/env bash
# Install a Theos tree on a Linux runner (Ubuntu) so tweaks and the tester IPA
# can be built without macOS.
#
# Usage: scripts/ci-setup-theos.sh <theos-dir> <theos-git-url> [sdk-version]
#   e.g. scripts/ci-setup-theos.sh "$PWD/theos" https://github.com/theos/theos 16.5
#
# What it installs into <theos-dir>:
#   - the Theos sources (cloned with submodules)
#   - toolchain/linux/iphone/bin/clang + ld64 (prebuilt iOS toolchain, L1ghtmann)
#   - sdks/iPhoneOS<sdk-version>.sdk (from github.com/theos/sdks, sparse checkout)
# and ldid is installed system-wide (apt, or built from source as a fallback).
set -euo pipefail

if [ "$#" -lt 2 ]; then
    echo "usage: $0 <theos-dir> <theos-git-url> [sdk-version]" >&2
    exit 2
fi

THEOS_DIR=$1
THEOS_SRC=$2
SDK_VERSION=${3:-16.5}
SDK_NAME="iPhoneOS${SDK_VERSION}.sdk"
TOOLCHAIN_URL="https://github.com/L1ghtmann/llvm-project/releases/latest/download/iOSToolchain-x86_64.tar.xz"

say() { printf '\n==> %s\n' "$*"; }

# ---------------------------------------------------------------- packages
say "Installing build dependencies (apt)"
sudo apt-get update -y
sudo apt-get install -y --no-install-recommends \
    git make perl rsync curl unzip xz-utils zip fakeroot \
    dpkg dpkg-dev build-essential libxml2-dev libssl-dev zlib1g-dev uuid-runtime \
    pkg-config libplist-dev

# ------------------------------------------------------------------- ldid
if ! command -v ldid >/dev/null 2>&1; then
    say "Installing ldid (apt)"
    if ! sudo apt-get install -y --no-install-recommends ldid; then
        say "apt has no ldid package; building ldid from source"
        tmp_ldid=$(mktemp -d)
        git clone --depth 1 https://github.com/ProcursusTeam/ldid.git "$tmp_ldid/ldid"
        git -C "$tmp_ldid/ldid" submodule update --init --recursive
        make -C "$tmp_ldid/ldid" -j"$(nproc)"
        sudo make -C "$tmp_ldid/ldid" install
    fi
fi
command -v ldid >/dev/null 2>&1 || { echo "ldid is not on PATH" >&2; exit 1; }

# ------------------------------------------------------------ Theos tree
if [ ! -f "$THEOS_DIR/makefiles/common.mk" ]; then
    say "Cloning Theos from $THEOS_SRC"
    rm -rf "$THEOS_DIR"
    git clone --depth 1 --recursive "$THEOS_SRC" "$THEOS_DIR"
fi
chmod +x "$THEOS_DIR"/bin/* 2>/dev/null || true

# ------------------------------------------------------------- toolchain
if [ ! -x "$THEOS_DIR/toolchain/linux/iphone/bin/clang" ]; then
    say "Downloading iOS toolchain (clang + ld64)"
    mkdir -p "$THEOS_DIR/toolchain"
    curl -fsSL "$TOOLCHAIN_URL" | tar -xJ -C "$THEOS_DIR/toolchain"
fi
test -x "$THEOS_DIR/toolchain/linux/iphone/bin/clang" || {
    echo "toolchain layout unexpected; contents of $THEOS_DIR/toolchain:" >&2
    ls -la "$THEOS_DIR/toolchain" >&2
    exit 1
}

# ------------------------------------------------------------------- SDK
if [ ! -d "$THEOS_DIR/sdks/$SDK_NAME" ]; then
    say "Fetching $SDK_NAME from theos/sdks (sparse checkout)"
    tmp_sdks=$(mktemp -d)
    git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks "$tmp_sdks/sdks"
    git -C "$tmp_sdks/sdks" sparse-checkout set "$SDK_NAME"
    mkdir -p "$THEOS_DIR/sdks"
    mv "$tmp_sdks/sdks/$SDK_NAME" "$THEOS_DIR/sdks/"
    rm -rf "$tmp_sdks"
fi
test -d "$THEOS_DIR/sdks/$SDK_NAME" || { echo "missing $SDK_NAME" >&2; exit 1; }

# ------------------------------------------------------------ sanity info
say "Theos ready at $THEOS_DIR"
"$THEOS_DIR/toolchain/linux/iphone/bin/clang" --version | head -n 1 || true
ldid -h 2>&1 | head -n 1 || true
ls "$THEOS_DIR/sdks"
