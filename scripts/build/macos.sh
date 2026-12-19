#!/usr/bin/env bash
set -euo pipefail
: "${PLATFORM_ARCH:?}" "${VARIANT:?}" "${PREPARED_SOURCE_DIR:?}"
source=$PREPARED_SOURCE_DIR
if [[ "${BUILD_CHANNEL:-stable}" == ci ]]; then
    [[ "${PLATFORM:-}" == macos ]] || exit 1
    source scripts/build/platform_ci_guard.sh
else
    python3 scripts/signing/production_config.py inputs
fi
python3 scripts/platform/platform_adapter.py "$source" --platform macos --arch "$PLATFORM_ARCH" --output .work/platform-profile.json
python3 scripts/platform/platform_commands.py "$source" macos "$PLATFORM_ARCH" setup
triplet=$(python3 -c 'import json;print(json.load(open(".work/platform-profile.json"))["triplet"])')
"$VCPKG_ROOT/vcpkg" install --triplet "$triplet" --x-install-root="$VCPKG_ROOT/installed" --x-manifest-root="$source"
# Follow the exact official macOS ARM deployment-target adjustments.
if [[ "$PLATFORM_ARCH" == x86_64 ]]; then
    mkdir -p "$source/target/release" "$source/target/x86_64-apple-darwin/release"
    rm -f "$source/target/release/liblibrustdesk.dylib" "$source/target/release/librustdesk.dylib" "$source/target/release/service"
    ln -s ../x86_64-apple-darwin/release/liblibrustdesk.dylib "$source/target/release/liblibrustdesk.dylib"
    ln -s ../x86_64-apple-darwin/release/service "$source/target/release/service"
    vcpkg_prefix="$VCPKG_ROOT/installed/x64-osx"
    if [[ ! -f "$vcpkg_prefix/include/libavutil/attributes.h" ]]; then
        rm -rf "$VCPKG_ROOT/installed/vcpkg" "$vcpkg_prefix" "$source/vcpkg_installed"
        "$VCPKG_ROOT/vcpkg" install --triplet x64-osx --host-triplet=x64-osx --x-install-root="$VCPKG_ROOT/installed" --x-manifest-root="$source"
    fi
    test -f "$vcpkg_prefix/include/libavutil/attributes.h"
    ARCHPREFERENCE=x86_64 \
    CARGO_BUILD_TARGET=x86_64-apple-darwin \
    VCPKGRS_TRIPLET=x64-osx \
    PKG_CONFIG_PATH="$vcpkg_prefix/lib/pkgconfig:${PKG_CONFIG_PATH:-}" \
    CPPFLAGS="-I$vcpkg_prefix/include ${CPPFLAGS:-}" \
    CFLAGS="-I$vcpkg_prefix/include ${CFLAGS:-}" \
    LDFLAGS="-L$vcpkg_prefix/lib ${LDFLAGS:-}" \
    python3 scripts/platform/platform_commands.py "$source" macos "$PLATFORM_ARCH" build
    dylib="$(find "$source/flutter/build/macos/Build/Products/Release/RustDesk.app" -name liblibrustdesk.dylib | head -n 1)"
    if [[ -f "$source/target/x86_64-apple-darwin/release/liblibrustdesk.dylib" ]]; then
        cp -f "$source/target/x86_64-apple-darwin/release/liblibrustdesk.dylib" "$dylib"
    fi
    file "$dylib"
else
    python3 scripts/platform/platform_commands.py "$source" macos "$PLATFORM_ARCH" build
fi
cd "$source"
codesign --force --deep --sign - ./flutter/build/macos/Build/Products/Release/RustDesk.app
create-dmg --skip-jenkins --icon 'RustDesk.app' 200 190 --hide-extension 'RustDesk.app' --window-size 800 400 --app-drop-link 600 185 "rustdesk-$UPSTREAM_VERSION-$PLATFORM_ARCH-unsigned.dmg" ./flutter/build/macos/Build/Products/Release/RustDesk.app
cd - >/dev/null
if [[ "${BUILD_CHANNEL:-stable}" == ci ]]; then
    python3 -m scripts.build.platform_ci_report "$source" macos "$PLATFORM_ARCH" "$VARIANT"
else
    python3 scripts/platform/platform_package.py create --tree "$source" --platform macos --arch "$PLATFORM_ARCH" --variant "$VARIANT"
fi
