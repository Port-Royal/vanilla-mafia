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

SimpleCov runs with the suite and fails it below 85% coverage. `NO_COVERAGE=1` turns SimpleCov off, which a partial
run needs.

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

**Required GitHub Secrets:**

| Secret | Description |
|--------|-------------|
| `SSH_PRIVATE_KEY` | Private key with access to the production VPS |
| `DEPLOY_SERVER` | Production server IP address |
| `RAILS_MASTER_KEY` | Contents of `config/master.key` |
| `REGISTRY_PASSWORD` | Classic PAT with `write:packages` scope for ghcr.io |
| `ADMIN_EMAIL` | Admin user email (used by `db:seed`) |
| `ADMIN_PASSWORD` | Admin user password (used by `db:seed`, only on first run) |
| `RESEND_API_KEY` | SMTP password for outgoing mail through Resend |
| `SENTRY_DSN` | Sentry error reporting |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Google sign-in through Devise |
| `BETTER_STACK_SOURCE_TOKEN`, `BETTER_STACK_INGESTING_HOST` | Log shipping to Better Stack |
| `APPLICATION_HOST` | Extra host name allowed by `config.hosts` |

**Manual deploy** (from a local machine):

```bash
export DEPLOY_SERVER=<server-ip>
export ADMIN_EMAIL=admin@example.com
export ADMIN_PASSWORD=<password>
bin/kamal deploy
```

Requires `gh` CLI authenticated (with `write:packages` scope) and `config/master.key` present locally. The other
secrets in `.kamal/secrets` are read from the environment as well; export the ones the deploy needs.

Scripts that run on the production host itself, outside the containers, are described in [ops/README.md](ops/README.md).

## Historical documents

`docs/archive/` keeps the documents from the project's bootstrap: the original rewrite prompt and the getting-started
guide for the first agent swarm. They describe the old PHP app and a domain model that no longer exists; do not follow
them.
