#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
output_dir="$repo_dir/dist"
build_dir=$(mktemp -d "${TMPDIR:-/tmp}/AppEnumGuardTester.XXXXXX")
module_cache=$(mktemp -d "${TMPDIR:-/tmp}/AppEnumGuardModules.XXXXXX")
app_dir="$build_dir/Payload/AppEnumGuardTester.app"

cleanup() {
    rm -rf "$build_dir" "$module_cache"
}
trap cleanup EXIT INT TERM

mkdir -p "$app_dir" "$output_dir"
ipa="$output_dir/AppEnumGuardTester_1.2_sandboxed.ipa"
min_ios=15.0

if command -v xcrun >/dev/null 2>&1 && xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    # macOS with Xcode: Apple's SDK, Apple clang, codesign.
    sdk=$(xcrun --sdk iphoneos --show-sdk-path)
    compile() {
        CLANG_MODULE_CACHE_PATH="$module_cache" xcrun --sdk iphoneos clang "$@"
    }
    sign_app() {
        codesign --force --sign - --timestamp=none "$app_dir"
    }
else
    # Linux (CI runner): Theos toolchain clang, iPhoneOS SDK from Theos, ldid.
    : "${THEOS:?THEOS must point to a Theos tree (see scripts/ci-setup-theos.sh)}"
    toolchain_clang="$THEOS/toolchain/linux/iphone/bin/clang"
    sdk=$(ls -d "$THEOS"/sdks/iPhoneOS*.sdk 2>/dev/null | sort -V | tail -n 1)
    if [ -z "$sdk" ] || [ ! -x "$toolchain_clang" ]; then
        echo "Theos toolchain or iPhoneOS SDK missing under $THEOS" >&2
        exit 1
    fi
    compile() {
        CLANG_MODULE_CACHE_PATH="$module_cache" "$toolchain_clang" \
            -target "arm64-apple-ios$min_ios" \
            -isysroot "$sdk" \
            -F "$sdk/System/Library/Frameworks" \
            "$@"
    }
    sign_app() {
        ldid -S "$app_dir/AppEnumGuardTester"
    }
fi

echo "Using SDK: $sdk"

compile \
    -arch arm64 \
    -miphoneos-version-min="$min_ios" \
    -fobjc-arc \
    -fmodules \
    -framework UIKit \
    -framework Foundation \
    "$repo_dir/Tester/main.m" \
    -o "$app_dir/AppEnumGuardTester"

cp "$repo_dir/Tester/Resources/Info.plist" "$app_dir/Info.plist"
cp "$repo_dir"/Tester/Resources/AppIcon-*.png "$app_dir/"
cp "$repo_dir"/Tester/Resources/AppChoice-*.png "$app_dir/"
sign_app

rm -f "$ipa"
(cd "$build_dir" && zip -qry "$ipa" Payload)

printf 'Built %s\n' "$ipa"
