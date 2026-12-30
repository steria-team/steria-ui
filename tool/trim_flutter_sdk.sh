#!/usr/bin/env bash
# Removes from a Flutter SDK what the analysis, the tests and the web build do
# not use, so that CI restores it from the cache faster. For CI only: such an
# SDK cannot build for Android or desktop.
# After a change here, change also the cache key in .github/actions/flutter/action.yml.
set -euo pipefail

cd "${1:?Usage: $0 <Flutter SDK directory>}"
[ -x bin/flutter ] || { echo "Not a Flutter SDK: $PWD" >&2; exit 1; }
before=$(du -sm . | cut -f1)

# Engines for Android and for desktop release builds.
rm -rf bin/cache/artifacts/engine/android-* \
  bin/cache/artifacts/engine/linux-x64-{profile,release}
# DevTools and the Dart runtimes with sanitizers.
rm -rf bin/cache/dart-sdk/bin/resources/devtools \
  bin/cache/dart-sdk/bin/dart*runtime_{asan,msan,tsan}
# Sources of the engine and examples.
rm -rf engine/src examples

# The history of Flutter. The tool needs only the current commit.
version=$(git describe --tags --exact-match)
url=$(git remote get-url origin)
new=$(mktemp -d)
git clone -q --depth 1 --no-checkout --branch "$version" "file://$PWD" "$new/sdk"
git -C "$new/sdk" remote set-url origin "$url"
rm -rf .git
mv "$new/sdk/.git" .git
rm -rf "$new"

echo "Flutter SDK: $before MB -> $(du -sm . | cut -f1) MB"
