#!/usr/bin/env bash
# Builds the app from the upstream repositories, each fetched into vendor/ at the commit pinned below with its
# patches/<repository> applied: Bare Kit with BARE_ENGINE=libqjsng, watchOS prebuilds of the addons the worklet loads,
# and the app.
#
#   ./build.sh            the steps up to app, in order
#   ./build.sh <step>...  only the named steps
#
# Steps:
#   sources   the repositories below in vendor/, at their pins, with their patches applied
#   deps      npm dependencies, with the patched JavaScript packages over them, here and in the repositories the
#             build uses
#   barekit   bare-kit-swift's framework for the three targets, then vendor/bare-kit-swift/BareKit.xcframework
#   addons    watchOS prebuilds of the addons the worklet loads, added to node_modules
#   app       the app for the watchOS simulator and, unsigned, for watchOS devices
#   run       the app in a watchOS simulator, a screenshot of it in build/simulator.png and its console in
#             build/console.log
#
# Needs Xcode (watchOS and watchOS Simulator SDKs), git, node, npm and xcodegen. npm always runs with
# --ignore-scripts.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENDOR="$ROOT/vendor"

# name url commit
REPOS=(
  "cmake-napi https://github.com/holepunchto/cmake-napi 4d7d7d7a7b53547a34b512881005d24bae2e494a" # v1.5.0
  "libuv https://github.com/libuv/libuv 840404ce8ba7cc0204be52389a6cfff9f2c90fb6"   # v1.53.0, what Bare fetches
  "bare https://github.com/holepunchto/bare 9c6ddfb9ee9af4a92d419862972ffdb763d0ee6b" # v1.40.2 (bare-kit fetches v1.40.1)
  "libjs https://github.com/holepunchto/libjs c2e87e6e4a3cc808b3702285222c4c494059a397" # what Bare fetches
  "libintrusive https://github.com/holepunchto/libintrusive 9f003c725fdcf014a8c922939e91c10892c34bd6"
  "bare-kit https://github.com/holepunchto/bare-kit 55e2905b713e9173eadf27c34e95b8deae5cff38"             # v3.5.2
  "bare-kit-swift https://github.com/holepunchto/bare-kit-swift 43785e7b1fef519bb8bad26580e855e21c5d235b" # v2.6.1
  "sodium-native https://github.com/holepunchto/sodium-native 3eb096c7f4560ac5e63b2f0362d60a8b01f2265a"   # v5.3.0
  "bare-foundation https://github.com/holepunchto/bare-foundation 649d6146ee910293cf794cd38d22d06a72354053" # v0.1.1
  "bare-switch-core https://github.com/holepunchto/bare-switch-core bf8261d9d31f6a5f079de983091d99da10a1ab9d" # v1.3.0
)

LIBQJSNG=b0e1b83407b8e467d22233a82ff8b69294eea863 # holepunchto/libqjsng, QuickJS-NG 0.18.0

TARGETS=("watchos-arm64-32:arm64-32:" "watchos-arm64:arm64:" "watchos-arm64-simulator:arm64:--simulator")

SIMULATOR="${SIMULATOR:-Apple Watch Series 11 (46mm)}"

log() { printf '\n== %s\n' "$*"; }

bare_make() { node "$ROOT/node_modules/bare-make/bin.js" "$@"; }

npm_ci() { (cd "$1" && npm ci --ignore-scripts --no-audit --no-fund --loglevel=error); }

npm_install() { (cd "$1" && npm install --ignore-scripts --no-audit --no-fund --loglevel=error); }

npm_overlay() { # dir repository...: installs copies of the patched repositories over what npm resolved
  local dir="$1" repos=()
  shift
  for r in "$@"; do repos+=("$VENDOR/$r"); done
  (cd "$dir" && npm install --no-save --install-links --ignore-scripts --no-audit --no-fund --loglevel=error \
    "${repos[@]}")
}

prebuild() { # dir defines...: the three targets, generated, built and installed into <dir>/prebuilds
  local src="$1" t name arch flags
  shift
  for t in "${TARGETS[@]}"; do
    IFS=: read -r name arch flags <<< "$t"
    rm -rf "$src/prebuilds/$name"
    # shellcheck disable=SC2086
    bare_make generate --source "$src" --build "$src/build/$name" --no-cache --platform watchos --arch "$arch" \
      $flags "$@"
    bare_make build --build "$src/build/$name"
    bare_make install --build "$src/build/$name" --prefix "$src/prebuilds"
  done
}

step_sources() {
  log "sources"
  local r name url commit dir patch

  for r in "${REPOS[@]}"; do
    read -r name url commit <<< "$r"
    dir="$VENDOR/$name"

    if [ ! -d "$dir/.git" ]; then
      git init --quiet "$dir"
      git -C "$dir" remote add origin "$url"
    fi

    git -C "$dir" fetch --quiet --depth 1 origin "$commit"
    git -C "$dir" reset --quiet --hard "$commit"
    git -C "$dir" clean --quiet -fdx

    for patch in "$ROOT/patches/$name"/*.patch; do
      if [ -f "$patch" ]; then git -C "$dir" apply "$patch"; fi
    done
  done
}

step_deps() {
  log "deps"
  npm_install "$ROOT"
  npm_overlay "$ROOT" bare-foundation bare-switch-core

  (cd "$VENDOR/libjs" && npm install --no-save --ignore-scripts --allow-git=none --no-audit --no-fund --loglevel=error)
  npm_ci "$VENDOR/bare"
  npm_overlay "$VENDOR/bare" cmake-napi
  npm_ci "$VENDOR/bare-kit"
  npm_overlay "$VENDOR/bare-kit" cmake-napi
  npm_install "$VENDOR/bare-kit-swift"
}

step_barekit() {
  log "barekit"
  local src="$VENDOR/bare-kit-swift"

  rm -rf "$src/prebuilds"
  prebuild "$src" \
    -D "FETCHCONTENT_SOURCE_DIR_GITHUB+HOLEPUNCHTO+BARE-KIT=$VENDOR/bare-kit" \
    -D "FETCHCONTENT_SOURCE_DIR_GITHUB+HOLEPUNCHTO+BARE=$VENDOR/bare" \
    -D "FETCHCONTENT_SOURCE_DIR_GITHUB+LIBUV+LIBUV=$VENDOR/libuv" \
    -D "FETCHCONTENT_SOURCE_DIR_GITHUB+HOLEPUNCHTO+LIBJS=$VENDOR/libjs" \
    -D "FETCHCONTENT_SOURCE_DIR_GITHUB+HOLEPUNCHTO+LIBINTRUSIVE=$VENDOR/libintrusive" \
    -D "BARE_ENGINE=github:holepunchto/libqjsng#$LIBQJSNG"

  # As holepunchto/actions/create-xcframework does.
  local prefix="$src/prebuilds" output="$src/BareKit.xcframework" temp="$src/build/xcframework" args=()
  rm -rf "$output" "$temp"
  for group in $(ls "$prefix" | sed -E 's/-(arm64-32|arm64|x64)//' | sort -u); do
    local framework="$temp/$group/BareKit.framework" binaries=()
    for target in $(ls "$prefix"); do
      if [ "$(echo "$target" | sed -E 's/-(arm64-32|arm64|x64)//')" = "$group" ]; then
        if [ ! -d "$framework" ]; then
          mkdir -p "$(dirname "$framework")"
          cp -R "$prefix/$target/BareKit.framework" "$framework"
        fi
        binaries+=("$prefix/$target/BareKit.framework/BareKit")
      fi
    done
    lipo -create -output "$framework/BareKit" "${binaries[@]}"
    if [ -f "$framework/BareKit.tbd" ]; then
      xcrun tapi stubify --filetype=tbd-v5 "$framework/BareKit" -o "$framework/BareKit.tbd"
    fi
    args+=(-framework "$framework")
  done
  xcodebuild -create-xcframework -output "$output" "${args[@]}"
  lipo -info "$output"/*/BareKit.framework/BareKit
}

step_addons() {
  log "addons"
  local src pinned resolved

  # The prebuild goes into the package npm resolved, so both must be the same version.
  pinned=$(node -p "require('$VENDOR/sodium-native/package.json').version")
  resolved=$(node -p "require('$ROOT/node_modules/sodium-native/package.json').version")
  if [ "$pinned" != "$resolved" ]; then
    echo "sodium-native: build.sh pins $pinned, npm resolved $resolved: pin the commit of v$resolved" >&2
    exit 1
  fi

  npm_install "$VENDOR/sodium-native"
  npm_overlay "$VENDOR/sodium-native" cmake-napi
  prebuild "$VENDOR/sodium-native"
  cp -R "$VENDOR"/sodium-native/prebuilds/watchos-* "$ROOT/node_modules/sodium-native/prebuilds/"

  npm_install "$VENDOR/bare-foundation"
  prebuild "$VENDOR/bare-foundation"
  mkdir -p "$ROOT/node_modules/bare-foundation/prebuilds"
  cp -R "$VENDOR"/bare-foundation/prebuilds/watchos-* "$ROOT/node_modules/bare-foundation/prebuilds/"

  # Built as published: builtins of Bare Kit that packages still load as addons of their own, and udx-native,
  # which hyperdht loads although the watch opens no socket.
  for name in bare-inspect bare-type udx-native; do
    src="$VENDOR/addons/$name"
    rm -rf "$src"
    mkdir -p "$VENDOR/addons"
    cp -R "$ROOT/node_modules/$name" "$src"
    npm_install "$src"
    npm_overlay "$src" cmake-napi
    prebuild "$src"
    cp -R "$src"/prebuilds/watchos-* "$ROOT/node_modules/$name/prebuilds/"
  done

  lipo -info "$ROOT"/node_modules/*/prebuilds/watchos-*/*.bare
}

xcode() { # sdk destination settings...
  local sdk="$1" destination="$2"
  shift 2
  (cd "$ROOT" && BARE_KIT_LOCAL=1 xcodebuild -scheme App -sdk "$sdk" -destination "$destination" \
    -derivedDataPath build/DerivedData "$@" build)
}

step_app() {
  log "app"
  local f
  rm -rf "$ROOT"/app/addons/*.xcframework "$ROOT/app/addons/addons.yml"
  (cd "$ROOT" && node_modules/.bin/bare-link --host watchos-arm64-32 --host watchos-arm64 \
    --host watchos-arm64-simulator --xcframework --out app/addons app/app.js)
  for f in sodium-native bare-foundation bare-inspect bare-type udx-native; do
    if ! compgen -G "$ROOT/app/addons/$f.*.xcframework" > /dev/null; then
      echo "bare-link linked no $f: run ./build.sh addons" >&2
      exit 1
    fi
  done
  # The project embeds the frameworks of the versions npm resolved, so it is generated after them.
  {
    echo "targets:"
    echo "  App:"
    echo "    dependencies:"
    for f in "$ROOT"/app/addons/*.xcframework; do echo "      - framework: $(basename "$f")"; done
  } > "$ROOT/app/addons/addons.yml"
  (cd "$ROOT" && xcodegen generate --quiet)
  xcode watchsimulator "platform=watchOS Simulator,name=$SIMULATOR"
  xcode watchos "generic/platform=watchOS" CODE_SIGNING_ALLOWED=NO
}

step_run() {
  log "run"
  local udid app="$ROOT/build/DerivedData/Build/Products/Debug-watchsimulator/App.app"
  udid=$(xcrun simctl list devices available | grep -F "    $SIMULATOR (" | grep -oE '[0-9A-F-]{36}' | head -1) || true
  if [ -z "$udid" ]; then
    echo "no available simulator named $SIMULATOR" >&2
    exit 1
  fi
  xcrun simctl bootstatus "$udid" -b > /dev/null
  xcrun simctl install "$udid" "$app"
  xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.ciranda.bare.watchos \
    > "$ROOT/build/console.log" 2>&1 &
  sleep 5
  xcrun simctl io "$udid" screenshot "$ROOT/build/simulator.png"
  xcrun simctl shutdown "$udid"
  cat "$ROOT/build/console.log"
}

if [ $# -eq 0 ]; then set -- sources deps barekit addons app; fi

for s in "$@"; do
  if ! declare -F "step_$s" > /dev/null; then
    echo "unknown step: $s" >&2
    exit 1
  fi
  "step_$s"
done
