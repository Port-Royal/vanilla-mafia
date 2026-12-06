# Production host tooling

Scripts that run on the production host itself, outside the app containers. Nothing here is deployed by Kamal:
install each one by hand as described below.

## Runner cleanup and disk alert (`runner_cleanup.sh`)

On 2026-10-20 the root filesystem filled up (gh-1076): the self-hosted GitHub Actions runners that live on the same
host (for other projects) keep every downloaded CodeQL bundle, Node version and runner update. With the disk full,
new containers failed in `db:prepare` with `SQLite3::IOException: disk I/O error`.

Once a week, as the `actions` user, the script:

- waits up to an hour for running jobs (`Runner.Worker`) to finish, and skips the cleanup if one is still running
- in every runner directory: keeps only the newest version of each `_work/_tool/<tool>`, empties `_work/_temp`,
  removes the `bin.<version>` / `externals.<version>` directories that `bin` / `externals` no longer point to, and
  removes `_diag` files older than 7 days
- removes files older than 30 days from `~/.gradle/caches` and `~/.npm/_cacache`
- checks usage of `/` and reports to a Sentry cron monitor: `error` above 80% (or when a removal failed), `ok`
  otherwise. A week without a report is a missed check-in, which Sentry alerts on as well

The Sentry monitor (slug `runner-cleanup`) is created or updated by the script on every run; it uses the one cron
monitor every Sentry plan includes.

### Settings

Read from the environment or from `~/.config/runner-cleanup.env` (another file via `ENV_FILE`). A setting in the
environment wins over the file, so a one-off override on the command line (`SENTRY_CRON_URL= …`, `DRY_RUN=1 …`) works
while the file is in place.

The file holds `KEY=value` lines, blank lines and `#` comments; whitespace around a line is dropped. It is read, not sourced: values are taken literally
(one pair of surrounding quotes is dropped), so `$HOME` or `$(…)` in a value is not expanded. Write paths out in full.
Any other line is reported as ignored in the script's output.

| Variable | Default | |
|---|---|---|
| `SENTRY_CRON_URL` | none, no check-ins | `https://o<org>.ingest.sentry.io/api/<project>/cron/runner-cleanup/<key>/` |
| `SENTRY_CRON_SCHEDULE` | `0 4 * * 1` | must match the crontab line |
| `SENTRY_CRON_TIMEZONE` | `UTC` | the host's time zone, which cron uses |
| `RUNNER_DIRS` | `$HOME/actions-runner*` | space-separated paths or globs |
| `CACHE_DIRS` | `$HOME/.gradle/caches $HOME/.npm/_cacache` | space-separated |
| `CACHE_MAX_AGE_DAYS` | `30` | |
| `DIAG_MAX_AGE_DAYS` | `7` | |
| `DISK_PATH` | `/` | |
| `DISK_ALERT_PERCENT` | `80` | error when usage is above it |
| `BUSY_WAIT_SECONDS` / `BUSY_POLL_SECONDS` | `3600` / `60` | how long to wait for running jobs |
| `DRY_RUN` | `0` | `1` lists what would be removed, removes nothing |

Paths must not contain spaces.

### Install

As the `actions` user on the production host:

1. Copy the script:

   ```sh
   mkdir -p ~/bin ~/.config
   curl -fsSL https://raw.githubusercontent.com/Port-Royal/vanilla-mafia/master/ops/runner_cleanup.sh -o ~/bin/runner_cleanup.sh
   chmod +x ~/bin/runner_cleanup.sh
   ```

2. Build `SENTRY_CRON_URL` from the app's DSN, `https://<key>@o<org>.ingest.sentry.io/<project>`, and write the env
   file. Replace every `<…>` placeholder, brackets included: the DSN `https://abc123@o45.ingest.sentry.io/678` gives
   `https://o45.ingest.sentry.io/api/678/cron/runner-cleanup/abc123/`. Keep the DSN's host as it is (e.g.
   `ingest.de.sentry.io`). The DSN is in Sentry under Project Settings → Client Keys, or in the running app container
   (`docker exec <container> printenv SENTRY_DSN`).

   ```sh
   cat > ~/.config/runner-cleanup.env <<'EOF'
   SENTRY_CRON_URL=https://o<org>.ingest.sentry.io/api/<project>/cron/runner-cleanup/<key>/
   SENTRY_CRON_TIMEZONE=<output of: timedatectl show -p Timezone --value>
   EOF
   chmod 600 ~/.config/runner-cleanup.env
   ```

3. Check what would be removed, without reporting to Sentry:

   ```sh
   DRY_RUN=1 SENTRY_CRON_URL= ~/bin/runner_cleanup.sh
   ```

4. Add the crontab entry (`crontab -e`), on the same schedule as `SENTRY_CRON_SCHEDULE`:

   ```
   0 4 * * 1 $HOME/bin/runner_cleanup.sh >> $HOME/runner_cleanup.log 2>&1
   ```

5. Test the alert: a run with a 1% threshold reports `error` and Sentry opens an issue; the next normal run reports
   `ok` and resolves it.

   ```sh
   DISK_ALERT_PERCENT=1 ~/bin/runner_cleanup.sh
   ~/bin/runner_cleanup.sh
   ```

The script is tested by `spec/ops/runner_cleanup_spec.rb`, against a fake runner tree with `pgrep`, `df` and `curl`
stubbed. After changing it, copy it to the host again (step 1).

### Longer term

Move the runners off the production host, or run them with `--ephemeral`, so CI never competes with the SQLite
database for disk.
