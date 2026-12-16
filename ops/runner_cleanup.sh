#!/usr/bin/env bash
# Frees disk taken by the self-hosted GitHub Actions runners on the production host and alerts on a full disk.
# Runs weekly from the `actions` user's crontab; see ops/README.md. gh-1076.
#
# 1. Waits (up to BUSY_WAIT_SECONDS) until no Runner.Worker process is running; if one still is, skips the cleanup.
# 2. In every runner directory: keeps only the newest version of each _work/_tool/<tool>, empties _work/_temp,
#    removes bin.<version> / externals.<version> directories the bin / externals symlinks no longer point to, and
#    removes _diag files older than DIAG_MAX_AGE_DAYS.
# 3. Removes files older than CACHE_MAX_AGE_DAYS from CACHE_DIRS (Gradle, npm).
# 4. Checks disk usage of DISK_PATH and reports to a Sentry cron monitor: error when usage is above
#    DISK_ALERT_PERCENT or a removal failed, ok otherwise. A run that never reports is a missed check-in in Sentry.
#
# Settings come from the environment or from ENV_FILE (KEY=value lines); the environment wins, so a setting given on
# the command line overrides the file. DRY_RUN=1 lists what would be removed.

set -uo pipefail

log() {
  printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

# The file is read, not sourced: values are taken literally (one pair of surrounding quotes is dropped), so nothing in
# it is expanded or run. Whitespace around a line is dropped. Blank lines and # comments are skipped; any other line
# that is not KEY=value is reported.
load_env_file() {
  local line key value number=0
  # No IFS= on purpose: read with the default IFS drops the whitespace around the line. Bash never takes IFS from
  # the environment, so this holds under cron too.
  while read -r line || [ -n "$line" ]; do
    number=$((number + 1))
    [[ "$line" =~ ^(#|$) ]] && continue
    if ! [[ "$line" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
      log "ignored line $number of $1: not KEY=value"
      continue
    fi
    key="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    if [[ "$value" =~ ^\"(.*)\"$ || "$value" =~ ^\'(.*)\'$ ]]; then
      value="${BASH_REMATCH[1]}"
    fi
    [ -n "${!key+set}" ] || printf -v "$key" '%s' "$value"
  done < "$1"
}

ENV_FILE="${ENV_FILE:-$HOME/.config/runner-cleanup.env}"
[ -r "$ENV_FILE" ] && load_env_file "$ENV_FILE"

RUNNER_DIRS="${RUNNER_DIRS:-$HOME/actions-runner*}"
CACHE_DIRS="${CACHE_DIRS:-$HOME/.gradle/caches $HOME/.npm/_cacache}"
CACHE_MAX_AGE_DAYS="${CACHE_MAX_AGE_DAYS:-30}"
DIAG_MAX_AGE_DAYS="${DIAG_MAX_AGE_DAYS:-7}"
DISK_PATH="${DISK_PATH:-/}"
DISK_ALERT_PERCENT="${DISK_ALERT_PERCENT:-80}"
BUSY_WAIT_SECONDS="${BUSY_WAIT_SECONDS:-3600}"
BUSY_POLL_SECONDS="${BUSY_POLL_SECONDS:-60}"
DRY_RUN="${DRY_RUN:-0}"
SENTRY_CRON_URL="${SENTRY_CRON_URL:-}"
SENTRY_CRON_SCHEDULE="${SENTRY_CRON_SCHEDULE:-0 4 * * 1}"
SENTRY_CRON_TIMEZONE="${SENTRY_CRON_TIMEZONE:-UTC}"

failed=0

remove() {
  local target
  for target in "$@"; do
    [ -e "$target" ] || [ -L "$target" ] || continue
    if [ "$DRY_RUN" = "1" ]; then
      log "would remove $target"
    elif rm -rf -- "$target"; then
      log "removed $target"
    else
      log "failed to remove $target"
      failed=1
    fi
  done
}

remove_found() {
  local entry
  while IFS= read -r -d '' entry; do
    remove "$entry"
  done
}

runner_busy() {
  pgrep -f Runner.Worker >/dev/null 2>&1
}

wait_until_idle() {
  local waited=0
  local step=$((BUSY_POLL_SECONDS > 0 ? BUSY_POLL_SECONDS : 1))
  while runner_busy; do
    [ "$waited" -ge "$BUSY_WAIT_SECONDS" ] && return 1
    sleep "$step"
    waited=$((waited + step))
  done
}

prune_tools() {
  local tool_dir version newest
  for tool_dir in "$1"/*/; do
    [ -d "$tool_dir" ] || continue
    tool_dir="${tool_dir%/}"
    newest="$(for version in "$tool_dir"/*/; do [ -d "$version" ] && basename "$version"; done | sort -V | tail -n 1)"
    [ -n "$newest" ] || continue
    for version in "$tool_dir"/*/; do
      version="$(basename "$version")"
      [ "$version" = "$newest" ] && continue
      remove "$tool_dir/$version" "$tool_dir/$version.complete"
    done
  done
}

prune_versioned() {
  local runner="$1" kind current candidate
  for kind in bin externals; do
    [ -L "$runner/$kind" ] || continue
    current="$(readlink -f "$runner/$kind")"
    for candidate in "$runner/$kind".*/; do
      candidate="${candidate%/}"
      [ -d "$candidate" ] || continue
      [ "$(readlink -f "$candidate")" = "$current" ] && continue
      remove "$candidate"
    done
  done
}

clean_runner() {
  local runner="$1"
  log "cleaning $runner"
  prune_tools "$runner/_work/_tool"
  if [ -d "$runner/_work/_temp" ]; then
    remove_found < <(find "$runner/_work/_temp" -mindepth 1 -maxdepth 1 -print0)
  fi
  prune_versioned "$runner"
  if [ -d "$runner/_diag" ]; then
    remove_found < <(find "$runner/_diag" -type f -mtime "+$DIAG_MAX_AGE_DAYS" -print0)
  fi
}

clean_cache() {
  local cache="$1"
  log "pruning $cache"
  remove_found < <(find "$cache" -type f -mtime "+$CACHE_MAX_AGE_DAYS" -print0)
  [ "$DRY_RUN" = "1" ] || find "$cache" -mindepth 1 -type d -empty -delete
}

check_in_id="$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen)"

sentry() {
  [ -n "$SENTRY_CRON_URL" ] || return 0
  curl -fsS -m 10 "$@" || log "Sentry check-in failed"
}

sentry_start() {
  local config
  config="$(printf '{"monitor_config":{"schedule":{"type":"crontab","value":"%s"},"timezone":"%s",%s},"status":"in_progress"}' \
    "$SENTRY_CRON_SCHEDULE" "$SENTRY_CRON_TIMEZONE" \
    '"checkin_margin":30,"max_runtime":120,"failure_issue_threshold":1,"recovery_threshold":1')"
  sentry -X POST -H "Content-Type: application/json" --data-raw "$config" \
    "${SENTRY_CRON_URL}?check_in_id=${check_in_id}"
}

sentry_finish() {
  sentry "${SENTRY_CRON_URL}?check_in_id=${check_in_id}&status=$1"
}

sentry_start

if wait_until_idle; then
  # Unquoted on purpose: RUNNER_DIRS and CACHE_DIRS are space-separated lists of paths or globs.
  for runner in $RUNNER_DIRS; do
    [ -d "$runner" ] || continue
    if runner_busy; then
      log "Runner.Worker started, $runner skipped"
      continue
    fi
    clean_runner "$runner"
  done
  for cache in $CACHE_DIRS; do
    [ -d "$cache" ] && clean_cache "$cache"
  done
else
  log "Runner.Worker still running, cleanup skipped"
fi

usage="$(df -P "$DISK_PATH" | awk 'NR == 2 { sub(/%/, "", $5); print $5 }')"
status=ok
message="disk usage on $DISK_PATH is ${usage}%"
if ! [[ "$usage" =~ ^[0-9]+$ ]]; then
  status=error
  message="could not read disk usage of $DISK_PATH"
elif [ "$usage" -gt "$DISK_ALERT_PERCENT" ]; then
  status=error
  message="$message, above ${DISK_ALERT_PERCENT}%"
fi
if [ "$failed" = "1" ]; then
  status=error
  message="$message; some removals failed"
fi
log "$message"

sentry_finish "$status"
[ "$status" = "ok" ]
