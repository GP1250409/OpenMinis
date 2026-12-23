#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp scripts/test_sideload_storage.swift "$tmp/main.swift"
for mode in original sideload; do
    flags=()
    if [[ $mode == sideload ]]; then flags=(-D MINIS_SIDELOAD); fi
    swiftc -swift-version 5 ${flags[@]+"${flags[@]}"} "$tmp/main.swift" src/ios/Shared/Platform/AppDirectories.swift -o "$tmp/test"
    "$tmp/test" --fresh
    "$tmp/test"
done
