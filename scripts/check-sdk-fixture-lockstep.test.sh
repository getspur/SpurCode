#!/usr/bin/env bash
set -euo pipefail

check="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/check-sdk-fixture-lockstep.sh"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
cd "$fixture"

export SPUR_NOTEBOOK_REPO="$fixture/spur-notebook"
rust_fixtures="$SPUR_NOTEBOOK_REPO/fixtures/port-store"
sdk_fixtures="$SPUR_NOTEBOOK_REPO/sdk/fixtures/port-store"
mkdir -p "$rust_fixtures" "$sdk_fixtures"
printf '{}\n' > "$rust_fixtures/manifest.json"
cp "$rust_fixtures/manifest.json" "$sdk_fixtures/manifest.json"
bash "$check"

printf '{"changed":true}\n' > "$sdk_fixtures/manifest.json"
if output=$(bash "$check" 2>&1) || [[ "$output" != *"is out of sync"* ]]; then
    printf 'expected mismatched notebook fixtures to fail\n%s\n' "$output" >&2
    exit 1
fi
