#!/bin/sh
# Regression tests for fetch_latest_version in install-safe-chain.sh.
# Runs the function in every available shell with curl and wget stubbed.
set -eu

repo=$(cd "$(dirname "$0")/../.." && pwd)
installer="$repo/install-scripts/install-safe-chain.sh"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Copy only the functions under test; the installer runs main when sourced.
for fn in command_exists error extract_tag_name fetch_latest_version; do
  sed -n "/^$fn() {/,/^}/p" "$installer"
done > "$work/functions.sh"

# Minimal PATHs, so the wget case cannot fall back to a system curl.
mkdir "$work/bin-curl" "$work/bin-wget"
for tool in grep sed head cat; do
  ln -s "$(command -v "$tool")" "$work/bin-curl/$tool"
  ln -s "$(command -v "$tool")" "$work/bin-wget/$tool"
done
printf '#!/bin/sh\ncat "$RELEASE_JSON"\n' > "$work/bin-curl/curl"
printf '#!/bin/sh\ncat "$RELEASE_JSON"\n' > "$work/bin-wget/wget"
chmod +x "$work/bin-curl/curl" "$work/bin-wget/wget"

# Same key order as the releases/latest API: tag_name comes before the
# body, and the response ends with the reactions object.
cat > "$work/pretty.json" <<'EOF'
{
  "url": "https://api.github.com/repos/AikidoSec/safe-chain/releases/1",
  "tag_name": "1.5.31",
  "target_commitish": "main",
  "name": "1.5.31",
  "body": "Pin with \"tag_name\": \"0.0.1\" in your config",
  "reactions": {
    "total_count": 1,
    "mentions_count": 1
  }
}
EOF
tr -d '\n' < "$work/pretty.json" > "$work/single-line.json"
tr -d '\n ' < "$work/pretty.json" > "$work/compact.json"
sed 's/"1\.5\.31"/"v2.0.0"/g' "$work/single-line.json" \
  > "$work/v-prefixed.json"
grep -v '"tag_name"' "$work/pretty.json" | tr -d '\n' > "$work/no-tag.json"

# Resolve the shells now: the stubbed PATHs do not contain them.
shells=""
for candidate in sh bash dash zsh "busybox sh"; do
  if path=$(command -v "${candidate%% *}" 2>/dev/null); then
    shells="$shells|$path${candidate#"${candidate%% *}"}"
  fi
done

failures=0

# expect <shell> <bin dir> <fixture> <expected version, empty for an error>
expect() {
  sh_cmd=$1; bin=$2; fixture=$3; expected=$4
  set +e
  actual=$(RELEASE_JSON="$work/$fixture.json" PATH="$work/$bin" \
    $sh_cmd -c ". '$work/functions.sh'; fetch_latest_version" 2>/dev/null)
  status=$?
  set -e

  if [ -n "$expected" ] && [ "$status" -eq 0 ] \
    && [ "$actual" = "$expected" ]; then
    result=ok
  elif [ -z "$expected" ] && [ "$status" -ne 0 ]; then
    result=ok
  else
    result=FAIL
    failures=$((failures + 1))
  fi
  printf '%-4s %-10s %-4s %-11s expected=%s actual=%s\n' "$result" \
    "${sh_cmd##*/}" "${bin#bin-}" "$fixture" "${expected:-<error>}" "$actual"
}

old_ifs=$IFS
IFS='|'
for shell in ${shells#|}; do
  IFS=$old_ifs
  for bin in bin-curl bin-wget; do
    expect "$shell" "$bin" pretty 1.5.31
    expect "$shell" "$bin" single-line 1.5.31
    expect "$shell" "$bin" compact 1.5.31
    expect "$shell" "$bin" v-prefixed v2.0.0
    expect "$shell" "$bin" no-tag ""
  done
done
IFS=$old_ifs

if [ "$failures" -ne 0 ]; then
  echo "$failures test(s) failed"
  exit 1
fi
echo "All tests passed"
