#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin ]]; then
    echo "Requires macOS 14 or later with Xcode and a window server." >&2
    exit 1
fi
output=$(mktemp -d "${TMPDIR:-/tmp}/convierto-check.XXXXXXXX")
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Convierto -name '*.swift' ! -name ConviertoApp.swift -print0)
xcrun swiftc -j 1 -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    "${sources[@]}" Tests/NativeSmoke.swift -o "$output/check"
"$output/check" "$output"
printf 'Native captures in %s\n' "$output"
