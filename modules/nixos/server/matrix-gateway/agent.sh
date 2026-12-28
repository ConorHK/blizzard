#!/usr/bin/env bash
set -euo pipefail
export PI_CODING_AGENT_DIR=$AGENT_DIR
install -D -m 0600 "$AGENT_MODELS" "$PI_CODING_AGENT_DIR/models.json"
read -ra extensions <<<"$AGENT_EXTENSIONS"
args=()
for e in "${extensions[@]}"; do
  args+=(-e "$e")
done
exec pi --mode rpc --no-session --offline \
  --no-extensions --no-skills --no-prompt-templates --no-context-files \
  --no-builtin-tools "${args[@]}" \
  --provider local --model "$AGENT_MODEL" \
  --system-prompt "$(<"$AGENT_PROMPT")"
