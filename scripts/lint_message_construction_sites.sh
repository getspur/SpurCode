#!/usr/bin/env bash
# INV-C2: reserve InteractiveInput::Message for user input. Detached
# completions enter the scheduler as SystemContinuation.
set -euo pipefail

reference='(^|[^[:alnum:]_])InteractiveInput[[:blank:]]*::[[:blank:]]*Message([^[:alnum:]_]|$)'
files=$(git grep -lE "$reference" -- 'crates/**/*.rs') || [[ $? -eq 1 ]]

failed=0
while IFS= read -r file; do
  handler=''
  unit_tests=0
  case "$file" in
    ''|crates/spur-core/tests/*|crates/spur-bot/tests/*) continue ;;
    crates/spur-cli/src/main.rs) handler=tui_input_to_interactive ;;
    crates/spur-bot/src/runtime.rs) handler=handle_chat_text ;;
    crates/spur-core/src/orchestrator/interactive_loop.rs) handler=run_interactive ;;
    crates/spur-core/src/continuation_bridge.rs|crates/spur-core/src/scheduler.rs) unit_tests=1 ;;
  esac

  # The textual lint uses rustfmt indentation to find scope boundaries. It
  # checks references too, since matching a variant uses the same syntax.
  if ! awk -v reference="$reference" -v handler="$handler" -v unit_tests="$unit_tests" '
    { opens_scope = 0 }
    allowed && $0 ~ ("^" indent "[}]") { allowed = 0 }
    handler != "" && $0 ~ ("^(    )?(pub[[:space:]]+)?(async[[:space:]]+)?fn[[:space:]]+" handler "[[:space:]]*\\(") {
      match($0, /^[[:blank:]]*/)
      indent = substr($0, RSTART, RLENGTH)
      allowed = opens_scope = 1
    }
    unit_tests && previous ~ /^#\[cfg\(test\)\][[:space:]]*$/ && /^mod tests[[:space:]]*[{]/ {
      indent = ""
      allowed = opens_scope = 1
    }
    $0 ~ reference && !allowed {
      printf "INV-C2 violation at %s:%d: Message reference outside user input handlers or tests\n%s\n", FILENAME, FNR, $0
      failed = 1
    }
    opens_scope && /[{].*[}][[:blank:]]*(\/\/.*|\/\*.*)?$/ { allowed = 0 }
    { previous = $0 }
    END { exit failed }
  ' "$file"; then
    failed=1
  fi
done <<< "$files"

[[ "$failed" -eq 0 ]] || exit 1
echo "INV-C2: OK"
