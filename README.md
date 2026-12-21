# Vanilla Mafia

A web application for tracking Mafia game results, player ratings, and awards.

## Requirements

- Ruby 4.0.10 (`.ruby-version`)
- Rails 8.1.4.1 (`Gemfile.lock`)
- SQLite 3
- libvips (image variants through `ruby-vips`)
- Node.js 24.11.1 (`.node-version`), for the JavaScript tests only

## Setup

```bash
bin/setup
```

`bin/setup` installs the gems, runs `bin/rails db:prepare` and starts `bin/dev` (the Rails server plus the Tailwind
watcher from `Procfile.dev`). Pass `--skip-server` to stop after the setup, `--reset` to rebuild the database.

### Seeding the database

`bin/rails db:prepare` seeds a database it creates; `bin/rails db:seed` seeds an existing one. `db/seeds.rb` creates
roles, grants, feature toggles, club document drafts, the default broadcast styles and sample announcements. To also
create an admin user, provide credentials via environment variables:

```bash
ADMIN_EMAIL=admin@example.com ADMIN_PASSWORD=your_secure_password bin/rails db:seed
```

### Feature toggles

Every key in `FeatureToggle::KEYS` must have a seed in `db/seeds.rb`: `db:seed` raises on a missing toggle, and CI runs
`bin/rails seeds:validate` to catch one before merge. When you add a key, add its seed in the same change.

## Running tests

### Ruby

```bash
bin/rails db:test:prepare
bin/rails tailwindcss:build  # system specs check visibility through the built Tailwind CSS
bundle exec rspec
```

SimpleCov runs with the suite and fails it below 85% coverage (`spec/rails_helper.rb`). A partial run cannot meet
the gate: `DISABLE_COVERAGE_GATE=1` keeps SimpleCov and its report but drops the 85% minimum, `NO_COVERAGE=1` does not
load SimpleCov at all (needed for evilution).

### JavaScript

Production JavaScript is served through importmap, with no bundler. Node is used in development only, to test it:

```bash
npm ci --ignore-scripts
npm test            # Vitest, test/javascript/**/*.test.js in jsdom
npm run test:watch
```

### Mutation testing

Ruby code uses [evilution](https://github.com/marinazzio/evilution):

```bash
NO_COVERAGE=1 bundle exec evilution run app/models/class_name.rb --jobs 1
```

Pass `--spec` (comma-separated) when the code is exercised by specs its path does not map to, e.g. a controller's
request specs.

JavaScript uses [Stryker](https://stryker-mutator.io/). Always pass `--mutate`, the default covers all of
`app/javascript`; the report is written to `tmp/stryker-report/index.html`:

```bash
npx stryker run --mutate app/javascript/path/to/file.js
```

## CI

`.github/workflows/ci.yml` runs on every pull request and on pushes to `master`: Brakeman and bundler-audit,
`bin/importmap audit`, RuboCop, `bin/rails seeds:validate`, the RSpec suite (system specs in a separate job, after
the Tailwind build), `npm audit --audit-level=high` and `npm test`.

`bin/ci` runs the same commands locally, one after another, and fails if any of them fails (`config/ci.rb`;
`spec/config/ci_spec.rb` fails when the two drift apart). It needs Chrome for the system specs and the network for the
audits, runs `npm ci --ignore-scripts` itself and only touches the test database.

## API

The live judge protocol has a token-authenticated JSON API under `/api/v1` (`config/routes.rb`), used by the MafHost
app. Its contract is described in
[docs/superpowers/specs/2026-12-02-mafhost-api-design.md](docs/superpowers/specs/2026-12-02-mafhost-api-design.md).

## Deployment

Deploys are automated via GitHub Actions + [Kamal](https://kamal-deploy.org/).

**Triggering a deploy:**

```bash
git tag v0.1.0
git push origin v0.1.0
```

Pushing a `v*` tag runs CI first; if all checks pass, Kamal deploys to the production VPS.

**Secrets.** `.github/workflows/deploy.yml` reads 13 GitHub secrets. `SSH_PRIVATE_KEY` goes to the SSH agent; the other
12 are passed to Kamal through `.kamal/secrets` (`REGISTRY_PASSWORD` under the name `KAMAL_REGISTRY_PASSWORD`), and
the 10 listed under `env.secret` in `config/deploy.yml` are injected into the app container.

`.kamal/secrets` reads every one of them with `$(printenv VAR)`: a variable that is not set deploys as an empty value
with no error. An empty `RESEND_API_KEY`, `SENTRY_DSN` or Google pair silently turns off mail, error reporting or
Google sign-in.

| Secret | Needed | Description |
|--------|--------|-------------|
| `SSH_PRIVATE_KEY` | yes (CI only) | Private key with access to the production VPS |
| `DEPLOY_SERVER` | yes | Production server IP address |
| `RAILS_MASTER_KEY` | yes | Contents of `config/master.key` |
| `REGISTRY_PASSWORD` | yes | Classic PAT with `write:packages` scope for ghcr.io |
| `RESEND_API_KEY` | yes | SMTP password for outgoing mail through Resend |
| `SENTRY_DSN` | yes | Sentry error reporting; empty disables it |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | yes | Google sign-in through Devise |
| `ADMIN_EMAIL`, `ADMIN_PASSWORD` | first deploy | Admin user created by `db:seed`, which the `post-deploy` hook runs on every deploy; the seed skips the admin when either is empty, and never changes an existing admin's password |
| `BETTER_STACK_SOURCE_TOKEN`, `BETTER_STACK_INGESTING_HOST` | no | Log shipping to Better Stack; off unless both are set (`config/initializers/logtail.rb`) |
| `APPLICATION_HOST` | no | Extra host name allowed by `config.hosts`; skipped when empty |

**Manual deploy** (from a local machine): export every required secret before `bin/kamal deploy`.
`KAMAL_REGISTRY_PASSWORD` falls back to the `gh` CLI token (authenticated with `write:packages` scope) and
`RAILS_MASTER_KEY` to `config/master.key`, so those two can stay unset when the fallback is available.

```bash
export DEPLOY_SERVER=<server-ip>
export RESEND_API_KEY=<resend-api-key>
export SENTRY_DSN=<sentry-dsn>
export GOOGLE_CLIENT_ID=<google-client-id>
export GOOGLE_CLIENT_SECRET=<google-client-secret>
# First deploy only: the admin user
export ADMIN_EMAIL=admin@example.com
export ADMIN_PASSWORD=<password>
# Optional
export BETTER_STACK_SOURCE_TOKEN=<token>
export BETTER_STACK_INGESTING_HOST=<host>
export APPLICATION_HOST=<host>
bin/kamal deploy
```

Scripts that run on the production host itself, outside the containers, are described in [ops/README.md](ops/README.md).

## Historical documents

[`docs/archive/`](docs/archive/) keeps the documents from the project's bootstrap: the original rewrite prompt and the
getting-started guide for the first agent swarm. They describe the old PHP app and a domain model that no longer
exists; do not follow them.
