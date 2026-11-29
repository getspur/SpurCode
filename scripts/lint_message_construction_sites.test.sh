#!/usr/bin/env bash
set -euo pipefail

lint="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/lint_message_construction_sites.sh"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
cd "$fixture"
git init -q

cli=crates/spur-cli/src/main.rs
bot=crates/spur-bot/src/runtime.rs
bot_test=crates/spur-bot/tests/runtime_flow.rs
loop=crates/spur-core/src/orchestrator/interactive_loop.rs
bridge=crates/spur-core/src/continuation_bridge.rs
mkdir -p "$(dirname "$cli")" "$(dirname "$bot")" "$(dirname "$bot_test")" "$(dirname "$loop")"

cat > "$cli" <<'RS'
fn tui_input_to_interactive() {
    spur_core::InteractiveInput::Message { blocks, interrupt }
}
RS
cat > "$bot" <<'RS'
impl BotRuntime {
    pub async fn handle_chat_text(&self) {
        spur_core::InteractiveInput::Message { blocks, interrupt }
    }
}
RS
printf 'matches!(input, spur_core::InteractiveInput::Message { .. });\n' > "$bot_test"
cat > "$loop" <<'RS'
impl Orchestrator {
    pub async fn run_interactive(&self) {
        scheduler.push_user(InteractiveInput::Message { blocks, interrupt });
    } // end of run_interactive
}
RS
cat > "$bridge" <<'RS'
fn report_detached_completion() {
    tx.try_send(InteractiveInput::SystemContinuation { session, continuation });
}

#[cfg(test)]
mod tests {
    fn fill_user_queue() {
        tx.try_send(InteractiveInput::Message { blocks, interrupt });
    }
} /* fixture helpers */
RS
git add crates
bash "$lint"

# Reject production code outside a permitted function, even in the same file.
cat >> "$bot" <<'RS'

impl BotRuntime {
    async fn handle_chat_text_background(&self) {
        spur_core::InteractiveInput::Message { blocks, interrupt }
    }
}
RS
# Reject detached completions sent as user messages, even after an inline test module.
cat >> "$bridge" <<'RS'

fn enqueue_detached_completion() {
    tx.try_send(InteractiveInput :: Message { blocks, interrupt });
}
RS

if output=$(bash "$lint" 2>&1) || [[ "$output" != *"$bot:9:"* || "$output" != *"$bridge:13:"* ]]; then
    printf 'expected both unauthorized Message sites to fail\n%s\n' "$output" >&2
    exit 1
fi

git checkout -- "$bot" "$bridge"
cat > "$cli" <<'RS'
fn tui_input_to_interactive() {} /* empty translation handler */

fn enqueue_detached_completion() {
    tx.try_send(InteractiveInput::Message { blocks, interrupt });
}
RS
cat >> "$loop" <<'RS'

fn enqueue_detached_completion() {
    tx.try_send(InteractiveInput::Message { blocks, interrupt });
}
RS
if output=$(bash "$lint" 2>&1) || [[ "$output" != *"$cli:4:"* || "$output" != *"$loop:8:"* ]]; then
    printf 'expected the allowed scope to end at its closing brace\n%s\n' "$output" >&2
    exit 1
fi
