#!/bin/sh
# End-to-end smoke test in a throwaway HOME, isolated from any running Magpie GUI.
# Verifies plugin load, gateway connect, own() switch, skills/instructions mapping,
# absence of mcp.json writes, and byte-identical restore on disconnect.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

if [ -z "${MAGPIE:-}" ]; then
  if command -v magpie >/dev/null 2>&1; then
    MAGPIE=$(command -v magpie)
  else
    MAGPIE=/Applications/magpie.app/Contents/MacOS/magpie
  fi
fi

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT

export HOME="$sandbox/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"

# Keep the sandbox gateway port away from a live Magpie on 127.0.0.1:3425, and
# disable keychain, account fetches, handover to a running app, and self-updates.
SANDBOX_PORT=${SANDBOX_PORT:-3499}
export MAGPIE_ADDR="127.0.0.1:$SANDBOX_PORT"
export MAGPIE_TEST_SANDBOX=1
export MAGPIE_NO_ACCOUNTS=1
export MAGPIE_NO_KEYCHAIN=1
export MAGPIE_NO_STATS=1
export MAGPIE_NO_HANDOVER=1
export MAGPIE_NO_INSTALL=1

CFG="$XDG_CONFIG_HOME/zimx/config.json"
AGENTS="$XDG_CONFIG_HOME/zimx/AGENTS.md"
NATIVE_MODEL="longcat/LongCat-2.6-Flash-Preview"
GW_MODEL="zimx-sb/sb-model"

mkdir -p "$XDG_CONFIG_HOME/zimx"
cat > "$CFG" <<'json'
{
  "api_key": "sk-user-native",
  "base_url": "https://api.example.com/v1",
  "model": "longcat/LongCat-2.6-Flash-Preview",
  "context_window": 128000
}
json
cp "$CFG" "$sandbox/original.json"

MCP_FILE="$XDG_CONFIG_HOME/zimx/mcp.json"
cat > "$MCP_FILE" <<'json'
{
  "mcpServers": {
    "user-own": {
      "command": "my-cmd",
      "args": ["--x"],
      "timeout_ms": 5000
    }
  }
}
json
cp "$MCP_FILE" "$sandbox/mcp-original.json"

# `plugin add` and `plugin list --json` both exit 0 when an agent plugin fails to
# load; the failure only shows up as a `didn't load` log line. Fail on it here.
magpie_cmd() {
  magpie_out=$("$MAGPIE" "$@" 2>&1) || {
    printf '%s\n' "$magpie_out" >&2
    return 1
  }
  case "$magpie_out" in
    *"didn't load"*)
      printf '%s\n' "$magpie_out" >&2
      echo "sandbox: plugin failed to load" >&2
      return 1
      ;;
  esac
  printf '%s\n' "$magpie_out"
}

assert_contains() {
  case "$1" in
    *"$2"*) ;;
    *)
      echo "sandbox: expected to find [$2] in:" >&2
      echo "$1" >&2
      exit 1
      ;;
  esac
}

assert_not_contains() {
  case "$1" in
    *"$2"*)
      echo "sandbox: did not expect [$2] in:" >&2
      echo "$1" >&2
      exit 1
      ;;
  esac
}

echo "sandbox: installing plugin from $here"
magpie_cmd plugin add "$here" >/dev/null
result=$(magpie_cmd plugin list --json)
assert_contains "$result" "$here"

result=$(magpie_cmd ls)
assert_contains "$result" "zimx"
assert_contains "$result" "~/.config/zimx/config.json"
echo "sandbox: ok - plugin loaded and zimx detected"

magpie_cmd provider add zimx-sb url=http://127.0.0.1:1/v1 key=sk-test-local models=sb-model >/dev/null
magpie_cmd provider set zimx-sb models=sb-model >/dev/null

result=$(magpie_cmd zimx "$GW_MODEL")
assert_contains "$result" "restart zimx"
content=$(cat "$CFG")
assert_contains "$content" '"model": "zimx-sb/sb-model"'
assert_contains "$content" "\"base_url\": \"http://127.0.0.1:$SANDBOX_PORT/v1\""
assert_not_contains "$content" "sk-user-native"
assert_contains "$content" '"context_window": 128000'
echo "sandbox: ok - gateway connect writes api_key/base_url/model only"

# Regression: the gateway model must not be listed as an own() native model, or
# selecting it again disconnects magpie and restores the old base_url/api_key.
result=$(magpie_cmd zimx "$GW_MODEL")
assert_not_contains "$result" "disconnected from magpie"
content=$(cat "$CFG")
assert_contains "$content" "\"base_url\": \"http://127.0.0.1:$SANDBOX_PORT/v1\""
assert_not_contains "$content" "sk-user-native"
echo "sandbox: ok - gateway model is not offered as an own() native model"

# mcp mapping is disabled until zimx accepts "type": Magpie refuses explicit
# assignments to zimx, and library sync leaves the user's mcp.json byte-identical.
if "$MAGPIE" library mcp add zimx-sb-mcp /usr/bin/true agents=zimx >"$sandbox/mcp-add.out" 2>&1; then
  echo "sandbox: assigning an MCP server directly to zimx unexpectedly succeeded" >&2
  cat "$sandbox/mcp-add.out" >&2
  exit 1
fi
if ! cmp -s "$sandbox/mcp-original.json" "$MCP_FILE"; then
  echo "sandbox: mcp.json changed after a refused mcp assignment" >&2
  exit 1
fi

magpie_cmd library mcp add zimx-sb-other http://127.0.0.1:3999/mcp >/dev/null
magpie_cmd library mcp agents zimx-sb-other claude >/dev/null
magpie_cmd library sync >/dev/null
if ! cmp -s "$sandbox/mcp-original.json" "$MCP_FILE"; then
  echo "sandbox: mcp.json changed during library sync" >&2
  exit 1
fi
echo "sandbox: ok - user mcp.json stays byte-identical (refused assign and library sync)"

# Skill mapping creates the skills dir itself and removes only its own links.
mkdir -p "$XDG_CONFIG_HOME/magpie/library/skills/zimx-sb-skill"
printf -- '---\nname: zimx-sb-skill\ndescription: sandbox skill\n---\n# Sandbox skill\n' \
  > "$XDG_CONFIG_HOME/magpie/library/skills/zimx-sb-skill/SKILL.md"
# `magpie library` refreshes the library index before `library skill agents` reads it.
magpie_cmd library >/dev/null
magpie_cmd library skill agents zimx-sb-skill zimx >/dev/null
if [ ! -f "$XDG_CONFIG_HOME/zimx/skills/zimx-sb-skill/SKILL.md" ]; then
  echo "sandbox: skill was not linked into zimx/skills" >&2
  exit 1
fi
magpie_cmd library skill agents zimx-sb-skill none >/dev/null
if [ -e "$XDG_CONFIG_HOME/zimx/skills/zimx-sb-skill" ] || [ -L "$XDG_CONFIG_HOME/zimx/skills/zimx-sb-skill" ]; then
  echo "sandbox: skill link was not removed on unassign" >&2
  exit 1
fi
echo "sandbox: ok - skill link and removal (auto-created skills/)"

printf 'sandbox rule 12345\n' | magpie_cmd library instructions set - >/dev/null
magpie_cmd library instructions agents zimx >/dev/null
if [ ! -f "$AGENTS" ]; then
  echo "sandbox: AGENTS.md was not written" >&2
  exit 1
fi
assert_contains "$(cat "$AGENTS")" "sandbox rule 12345"
magpie_cmd library instructions agents none >/dev/null
if [ -f "$AGENTS" ]; then
  assert_not_contains "$(cat "$AGENTS")" "sandbox rule 12345"
fi
echo "sandbox: ok - AGENTS.md instruction block write and strip"

result=$(magpie_cmd zimx "$NATIVE_MODEL")
assert_contains "$result" "is zimx's own"
content=$(cat "$CFG")
assert_contains "$content" '"api_key": "sk-user-native"'
assert_contains "$content" '"base_url": "https://api.example.com/v1"'
assert_contains "$content" "\"model\": \"$NATIVE_MODEL\""
echo "sandbox: ok - switching back to own() model restores endpoint and key"

magpie_cmd zimx "$GW_MODEL" >/dev/null
magpie_cmd zimx disconnect >/dev/null
if ! cmp -s "$sandbox/original.json" "$CFG"; then
  diff -u "$sandbox/original.json" "$CFG" >&2 || true
  echo "sandbox: config.json was not restored byte-for-byte" >&2
  exit 1
fi
if ! cmp -s "$sandbox/mcp-original.json" "$MCP_FILE"; then
  echo "sandbox: mcp.json was not preserved byte-for-byte at the end" >&2
  exit 1
fi
echo "sandbox: all checks passed"
