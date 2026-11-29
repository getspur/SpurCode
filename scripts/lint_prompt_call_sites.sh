#!/usr/bin/env bash
# INV-C1: only `run_interactive` and its notification drain helper may call
# `.prompt(` on AgentConnection.
set -euo pipefail

src=crates/spur-core/src
interactive_loop=$src/orchestrator/interactive_loop.rs
notification_drain=$src/notification_drain.rs

# git grep uses the system's extended regular expressions. Use a POSIX
# identifier boundary so the same calls are found on Linux and macOS.
matches=$(git grep -nE '(^|[^[:alnum:]_])connection[.]prompt[(]' -- "$src/") || [[ $? -eq 1 ]]
failed=0
while IFS=: read -r file line source; do
  [[ -z "$file" || "$file" == "$notification_drain" ]] && continue

  # Best-effort function check for the interactive loop's Rust source.
  if [[ "$file" == "$interactive_loop" ]] && awk -v line="$line" '
    NR > line { exit }
    /^[[:space:]]*(pub(\([^)]*\))?[[:space:]]+)?(const[[:space:]]+)?(async[[:space:]]+)?(unsafe[[:space:]]+)?fn[[:space:]]+/ {
      allowed = $0 ~ /fn[[:space:]]+run_interactive[[:space:]]*\(/
    }
    END { exit !allowed }
  ' "$file"; then
    continue
  fi

  printf 'INV-C1 violation at %s:%s: prompt call outside run_interactive or notification drain\n%s\n' "$file" "$line" "$source"
  failed=1
done <<< "$matches"

[[ "$failed" -eq 0 ]] || exit 1
echo "INV-C1: OK"
