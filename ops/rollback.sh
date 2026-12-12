#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/release-common.sh"

if [[ ${1:-} != --locked ]]; then
  exec flock --nonblock --conflict-exit-code 75 --close "$CRM_ROOT/.release.lock" \
    "$SCRIPT_DIR/rollback.sh" --locked "$@"
fi
shift

[[ $# -le 1 ]] || fail 'Usage: rollback.sh [release-folder-name]'
current=$(current_release) || fail 'The current release link is invalid. Inspect it before rolling back.'
target=''

if [[ $# == 1 ]]; then
  valid_release_name "$1" || fail 'Invalid release name.'
  target="$RELEASES/$1"
  [[ -d "$target" && ! -L "$target" && -f "$target/.healthy" ]] || fail 'The requested release has not passed health checks.'
else
  while IFS= read -r path; do
    if [[ -z "$current" || $path < $current ]]; then
      target=$path
      break
    fi
  done < <(healthy_releases)
fi

[[ -n "$target" ]] || fail 'No older healthy release. Supply a retained release name if appropriate.'
[[ $target != "$current" ]] || fail 'That release is already active.'

recover_on_failure() {
  local status=$1
  trap - EXIT HUP INT TERM
  if (( status != 0 )); then
    if [[ -n "$current" && -f "$current/.healthy" ]] && activate_release "$current"; then
      printf 'Original release restored and verified.\n' >&2
    else
      printf 'CRITICAL: original release could not be verified. Escalate.\n' >&2
    fi
  fi
  exit "$status"
}

trap 'recover_on_failure "$?"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

activate_release "$target" || fail 'Rollback target failed reload or health checks.'
trap - EXIT HUP INT TERM
printf 'Rollback verified. Active release is %s\n' "${target##*/}"
