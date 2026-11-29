#!/usr/bin/env bash
set -euo pipefail

lint="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/lint_prompt_call_sites.sh"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
cd "$fixture"
git init -q

src=crates/spur-core/src
loop=$src/orchestrator/interactive_loop.rs
mkdir -p "$src/orchestrator"
cat > "$loop" <<'RS'
impl Orchestrator {
    pub async fn run_interactive(&self) {
        b.connection.prompt(request).await;
    }
}
RS
printf '    connection.prompt(request).await;\n' > "$src/notification_drain.rs"
printf '    other_connection.prompt(request).await;\n' > "$src/other.rs"
git add "$src"

bash "$lint"

cat >> "$loop" <<'RS'
impl Orchestrator {
    async fn run_interactive_extra(&self) {
        b.connection.prompt(request).await;
    }
}
RS
if output=$(bash "$lint" 2>&1) || [[ "$output" != *"$loop:8"* ]]; then
    printf 'expected prompt outside run_interactive to fail\n%s\n' "$output" >&2
    exit 1
fi

git checkout -- "$loop"
printf '    b.connection.prompt(request).await;\n' > "$src/other.rs"
if output=$(bash "$lint" 2>&1) || [[ "$output" != *"$src/other.rs:1"* ]]; then
    printf 'expected prompt outside the allowed files to fail\n%s\n' "$output" >&2
    exit 1
fi
