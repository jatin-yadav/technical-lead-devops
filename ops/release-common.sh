#!/usr/bin/env bash

export CRM_ROOT=${CRM_ROOT:-/opt/correm/crm}
RELEASES="$CRM_ROOT/releases"
CURRENT="$CRM_ROOT/current"
KEEP_RELEASES=5

fail() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

valid_release_name() {
  [[ $1 =~ ^[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9]+$ ]]
}

current_release() {
  if [[ ! -L "$CURRENT" ]]; then
    [[ ! -e "$CURRENT" ]] || return 1
    return 0
  fi

  local target
  target=$(readlink -- "$CURRENT") || return 1
  [[ $target == "$RELEASES/${target##*/}" && -d "$target" && ! -L "$target" ]] || return 1
  valid_release_name "${target##*/}" || return 1
  printf '%s\n' "$target"
}

switch_current() {
  local temp_dir result=0
  temp_dir=$(mktemp -d "$CRM_ROOT/.switch.XXXXXX") || return 1
  ln -s -- "$1" "$temp_dir/current" && mv -Tf -- "$temp_dir/current" "$CURRENT" || result=1
  rm -f -- "$temp_dir/current"
  rmdir -- "$temp_dir"
  return "$result"
}

verify_release() {
  local expected attempt consecutive=0
  expected=$(cat -- "$1/.release-sha") || return 1
  for attempt in {1..10}; do
    if curl --silent --fail --max-time 2 http://127.0.0.1:4000/health |
      node -e '
        const fs = require("node:fs");
        try {
          const health = JSON.parse(fs.readFileSync(0, "utf8"));
          process.exit(health.status === "ok" && health.release === process.argv[1] ? 0 : 1);
        } catch {
          process.exit(1);
        }
      ' "$expected"; then
      consecutive=$((consecutive + 1))
      if (( consecutive == 3 )); then
        return 0
      fi
    else
      consecutive=0
    fi
    sleep 1
  done
  printf 'Health verification failed for %s\n' "$expected" >&2
  return 1
}

activate_release() {
  switch_current "$1" &&
    pm2 startOrReload "$CRM_ROOT/ops/ecosystem.config.cjs" --only correm-crm --update-env &&
    verify_release "$1"
}

healthy_releases() {
  local path
  for path in "$RELEASES"/*; do
    if [[ -d "$path" && ! -L "$path" && -f "$path/.healthy" ]] &&
      valid_release_name "${path##*/}"; then
      printf '%s\n' "$path"
    fi
  done | LC_ALL=C sort -r
}

prune_releases() {
  local guaranteed_previous=$1 active=$2 path kept=1
  if [[ -n "$guaranteed_previous" ]]; then
    kept=2
  fi
  while IFS= read -r path; do
    [[ $path == "$active" || $path == "$guaranteed_previous" ]] && continue
    if (( kept < KEEP_RELEASES )); then
      kept=$((kept + 1))
    else
      rm -rf -- "$path" || return 1
    fi
  done < <(healthy_releases)
}
