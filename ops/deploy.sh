#!/usr/bin/env bash
set -euo pipefail
umask 027

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/release-common.sh"

if [[ ${1:-} != --locked ]]; then
  exec flock --nonblock --conflict-exit-code 75 --close "$CRM_ROOT/.release.lock" \
    "$SCRIPT_DIR/deploy.sh" --locked "$@"
fi
shift

[[ $# == 3 && $1 =~ ^[0-9a-f]{40}$ && $2 =~ ^[0-9]+$ && $3 =~ ^[0-9]+$ ]] ||
  fail 'Expected a Git SHA, a run ID and an attempt number.'
sha=$1
previous=$(current_release) || fail 'The current release link is invalid. Inspect it before deploying.'
if [[ -n "$previous" && ! -f "$previous/.healthy" ]]; then
  fail 'The current release is unverified. Run rollback.sh and verify service before deploying.'
fi

stage=''
candidate=''
activation_started=0

finish() {
  local status=$1
  trap - EXIT HUP INT TERM
  set +e
  if (( status != 0 && activation_started == 1 )); then
    if [[ -n "$previous" ]]; then
      printf 'Deployment failed. Restoring %s\n' "${previous##*/}" >&2
      if activate_release "$previous"; then
        printf 'Automatic rollback verified.\n' >&2
        rm -rf -- "$candidate"
      else
        printf 'CRITICAL: automatic rollback could not be verified. Preserving the candidate for inspection.\n' >&2
      fi
    else
      printf 'First deployment failed. Stopping the app because no prior release exists.\n' >&2
      if pm2 delete correm-crm; then
        rm -f -- "$CURRENT"
        rm -rf -- "$candidate"
      else
        rm -f -- "$CURRENT"
        printf 'CRITICAL: the failed first deployment may still be running.\n' >&2
      fi
    fi
  fi
  if [[ -n "$stage" ]]; then
    rm -rf -- "$stage"
  fi
  exit "$status"
}

trap 'finish "$?"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

stage=$(mktemp -d "$RELEASES/.staging.XXXXXX")
tar -xzf - --no-same-owner --no-same-permissions -C "$stage"
[[ -f "$stage/package-lock.json" && -f "$stage/server.js" ]] || fail 'Archive lacks package-lock.json or server.js.'
if [[ -e "$stage/.healthy" || -L "$stage/.healthy" || -e "$stage/.release-sha" || -L "$stage/.release-sha" ]]; then
  fail 'Archive contains reserved release metadata.'
fi
(cd -- "$stage" && npm ci --omit=dev)
printf '%s\n' "$sha" > "$stage/.release-sha"

release_name="$(date -u +%Y%m%dT%H%M%SZ)-$2-$3"
candidate="$RELEASES/$release_name"
[[ ! -e "$candidate" && ! -L "$candidate" ]] || fail 'A release with this identifier already exists.'
mv -T -- "$stage" "$candidate"
stage=''

activation_started=1
activate_release "$candidate" || fail "Candidate failed reload or health checks: $release_name"
touch -- "$candidate/.healthy"
activation_started=0

printf 'Active release %s serves %s\n' "$release_name" "$sha"
prune_releases "$previous" "$candidate" || printf 'WARNING: release cleanup needs attention.\n' >&2
