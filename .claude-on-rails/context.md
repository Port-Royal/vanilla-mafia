# ClaudeOnRails Context

This project uses ClaudeOnRails with a swarm of specialized agents for Rails development.

## Project Information
- **Rails Version**: 8.1.2
- **Ruby Version**: 4.0.1
- **Project Type**: Full-stack Rails
- **Test Framework**: RSpec
- **Turbo/Stimulus**: Enabled

## Swarm Configuration

The claude-swarm.yml file defines specialized agents for different aspects of Rails development:
- Each agent has specific expertise and works in designated directories
- Agents collaborate to implement features across all layers
- The architect agent coordinates the team

## Development Guidelines

When working on this project:
- Follow Rails conventions and best practices
- Write tests for all new functionality
- Use strong parameters in controllers
- Keep models focused with single responsibilities
- Extract complex business logic to service objects
- Ensure proper database indexing for foreign keys and queries

### RSpec Style

Write specs using `let_it_be`/`let`/`let!` declarations and nested `context` blocks:
- Prefer `let_it_be` (from test-prof) over `let!` for test data that does not need to be recreated per example — this creates records once per describe/context group
- Use `let!` only when records are redefined in nested contexts or mutated by examples
- Use `context` blocks to group scenarios (e.g., `context "when games_count is zero"`)
- Do **not** declare variables inside `it` blocks — use `let` instead
- Keep `it` blocks focused on expectations only

## Mutation Testing

This project uses evilution for mutation testing. Mutant was dropped in #972 once evilution closed the reporting
gaps that kept it (per-subject scores, failing runs on spec-less files, block-unwrap and hash-pair operators); the
side-by-side data lives in `.artifacts.local/regular-evilution-feedback.log`. Dated plans and specs under
`docs/superpowers/` that mention mutant are records of past work and are intentionally left as written — do not follow
their mutant steps.

### Evilution

[Evilution](https://github.com/marinazzio/evilution) is a Prism-based mutation testing tool with structured JSON output.
The CLI version is the one in `Gemfile.lock` (`bundle exec evilution version`); these notes match 1.6.1. The MCP server
is started by `.mcp.json` without `bundle exec`, so it loads the newest evilution gem installed, which can differ from
the lockfile (#1377). Since 1.0 the CLI flags, config keys, session JSON, MCP tool schemas and exit codes follow SemVer,
but minor releases add operators and subjects and can change defaults (1.6.0: stop-on-kill, adaptive timeout, per-worker
database copies), so scores can move after an upgrade. The project has no `.evilution.yml`: the defaults apply.

#### Running Evilution
- **Disable coverage**: prefix runs with `NO_COVERAGE=1` — otherwise SimpleCov loads and rewrites `coverage/.resultset.json` in every forked mutation child
- **Single file**: `bundle exec evilution run app/models/your_model.rb` (`mutate` is an alias of `run`, `evil` of `evilution`)
- **Line range**: `app/models/your_model.rb:15-30` (also `:15` and `:15-`); only mutations that change a line in the range are kept
- **Specific subject**: `--target 'YourClass#method_name'`; also `'YourClass.scope_or_class_method'`, `'Foo#'` / `'Foo.'`
  (all instance / class methods), `'Foo*'`, `descendants:Foo`, `'source:app/models/**/*.rb'`. Quote targets in zsh: `?` and `*` are globs
- **Changed lines only**: `--since origin/master` mutates only the lines changed since the merge base, uncommitted and untracked files included
- **Spec choice**: `--spec a_spec.rb,b_spec.rb` or `--spec-dir DIR` — see "Choosing the spec" below
- **Example targeting off**: `--no-example-targeting` — see "Example targeting" below
- **Parallel**: `--jobs N` / `-j N` — see "Rails, SQLite and parallel runs" below
- **Output**: `--format json|html`, `--output FILE`, `--no-progress`, `--verbose` (error class and backtrace for errored mutations)
- **Gates**: `--min-score 0.8` exits non-zero below the threshold; `--fail-fast[=N]` stops after N survivors (default 1)
- **Iterating**: `--incremental` caches verdicts per subject (killed, survived, timeout) in `tmp/evilution_cache/` until the
  method, its specs or the run's settings change; `--suggest-tests` adds RSpec code for each survivor; `--save-session`
  writes the run to `.evilution/results/`
- **Timeout**: adaptive by default — 10 × the baseline time of the mutation's spec files, clamped to 10–60 s; a mutation
  that times out under a limit shorter than 30 s is re-run under 30 s. `--timeout N` sets a fixed limit;
  `--timeout-factor`, `--timeout-floor`, `--timeout-ceiling` tune the adaptive one
- **Stop on kill**: on by default, each mutation's test run stops at the first failing example; `--no-stop-on-kill` runs them all

#### Example targeting
By default (`--example-targeting lexical`) each mutation runs only the examples whose body names the mutated method or
class. Survivors are meant to be re-run against the whole spec file before they are reported, yet in this project the
default has repeatedly reported survivors that the specs kill: request specs that go through a route, examples that
assert on output (`at_css`, `scene.slug`), Shoulda one-liners (`it { is_expected.to validate_presence_of(:name) }`),
constants and `before_action` guards never name the mutated method. Pass `--no-example-targeting` for controllers, for
models with validations, callbacks or constants, and whenever a survivor looks killed by an existing spec. Other modes:
`--example-targeting coverage` runs the examples that execute the mutated line (and reports mutations on lines no
example runs as `uncovered`), `--example-targeting full_file` is the same as `--no-example-targeting`. The MCP tool has
no example-targeting parameter: use the CLI when you need it off.

#### Rails, SQLite and parallel runs
- **Isolation and preload**: `--isolation auto` (default) resolves to `fork` on Rails, and the CLI preloads
  `spec/rails_helper.rb` in the parent so forked children inherit the booted app. `--no-preload` turns this off;
  `--warmup rails` also warms I18n, routes and asset paths once in the parent
- **SQLite under `--jobs N`**: when the app is preloaded, each worker copies `storage/test.sqlite3` to a temporary file and
  uses its copy (`--no-copy-worker-databases` turns it off). There is no copy with `--no-preload` or in an MCP run
  without `preload`; `config/database.yml` does not interpolate `TEST_ENV_NUMBER`, so the workers then share one file.
  Infrastructure crashes (`SQLite3::BusyException`, `ActiveRecord::StatementTimeout`, deadlocks) are reported `neutral`
  and re-run one at a time after the pool finishes. The project rule below (`--jobs 1` for specs that touch the
  database) still applies
- **Baseline**: each spec file runs once before the mutations. A mutation whose specs fail only on examples that were
  already failing is `neutral`; survivors of a red spec file are still survivors. `--no-baseline` skips the baseline
  (and the adaptive timeout with it)
- **Unresolved files**: a target file that resolves to no spec fails the run whatever the score; pass `--spec`, or
  `--fallback-full-suite` to run the whole suite for it
- **Handled, no workaround needed**: Rails 8 `enum` models (a mutant that blanks an enum key is a kill),
  `ActiveSupport::Concern` with `included` / `prepended` blocks, Zeitwerk autoloading, `require_relative`, and
  Cyrillic strings in source files

#### What gets mutated
- Methods, and code outside them: scopes with a literal body (`Game.recent`), callback and validation declarations
  (`Vote.validates(:for_lift)`, `Foo.before_save`), the same inside a concern's `included` / `prepended` block, constant
  assignments (`Foo::LIMIT`), and `Data.define` / `Struct.new` definitions
- `--profile strict` (or `--strict`) adds aggressive operators for pre-merge audits; the `default` profile is the norm here
- To leave code unmutated: `# evilution:disable` comments (`--show-disabled` lists what they skipped),
  `--skip-sites logging,debug_output,error_messages,requires`, `--skip-heredoc-literals`, `ignore_patterns` in a config file

#### Statuses
- Counted in the score: `killed`, `survived`, `timeout`, and `uncovered` (only under coverage targeting; counts as a survivor)
- Left out of the score: `error`, `neutral` (no verdict: already-failing examples or an infrastructure crash),
  `equivalent`, `unresolved` (no spec found), `unparseable`
- A mutant that makes its own file fail to load is `killed` when the original file loads; a test process that dies
  while the tests run is `killed` too (`error_message` starts with `load failed:` / `child died`)
- The text and JSON reports also score each subject separately (JSON `subjects`), and the score line says how many
  mutations were left out (`Score: X% (k/v verified of N mutations, M neutral)`)
- Full glossary: MCP `evilution-info` with `action: "statuses"`

#### Inspection commands (no mutation run needed)
- **List subjects**: `bundle exec evilution subjects app/models/foo.rb` — every subject with its line and mutation count (takes `--since`)
- **List test mappings**: `bundle exec evilution tests list app/models/foo.rb` — the spec file(s) each source resolves to
- **Preview mutations**: `bundle exec evilution util mutation -e 'def foo; x > 0; end'`
- **Show environment**: `bundle exec evilution environment show` — effective settings, config file and versions
- **Sessions**: `bundle exec evilution session list|show|diff|gc` (`--limit N`, `--since DATE`, `--older-than 30d`, `--results-dir DIR`)
- **Compare two saved runs**: `bundle exec evilution compare --against OLD.json --current NEW.json` — fixed / new /
  persistent / flaky / reintroduced buckets

#### MCP integration
`evilution mcp` serves three tools (the old `evilution-session-list|show|diff` tools are gone):
- **evilution-mutate**: a mutation run with JSON results. Parameters: `files` (line ranges allowed), `target`, `since`,
  `spec`, `jobs`, `timeout`, `fail_fast`, `stop_on_kill`, `skip_sites`, `incremental`, `save_session`, `suggest_tests`,
  `integration`, `isolation`, `baseline`, `preload`, `skip_config`, `verbosity` (`summary` by default, `minimal`, `full`).
  Preload is off under MCP: pass `preload: "spec/rails_helper.rb"` for this Rails app. There is no example-targeting
  parameter (see above)
- **evilution-session**: `action` `list`, `show` or `diff` over saved sessions
- **evilution-info**: `action` `subjects`, `tests`, `environment`, `statuses` or `feedback`
- Restart the MCP server after installing a new evilution: the running process keeps the old gem loaded

#### Choosing the spec (`--spec`)
Evilution maps a source file to one spec by its path. Pass `--spec` (comma-separated) whenever the code is exercised
by specs the path does not lead to, or the run reports survivors the suite actually kills:
- a controller → its request specs (e.g. `spec/requests/judge/breakdowns_spec.rb,spec/requests/judge/breakdown_days_spec.rb`)
- a class tested through another class's spec (e.g. `timeline/night_warnings.rb` → `spec/models/game_breakdown/timeline/warnings_spec.rb`)
- a data migration → its spec under `spec/migrations/` (run `migration.migrate(:up)` there so `up` is exercised)
- `includes()` / eager-load mutations → add `--related-specs-heuristic`, which appends the related request, integration,
  feature and system specs, where an unused or missing eager load actually shows

A file whose spec cannot kill `method_body_to_raise` is not exercised by that spec — fix the mapping first.

### Workflow
1. Write or modify code
2. Write RSpec tests that pass
3. Run **evilution** (via MCP tool or CLI) against the changed file(s) with `NO_COVERAGE=1` — fix any surviving mutants
4. Use `--jobs 1` when the specs touch the SQLite test database; after an interrupted run, `bin/rails db:test:prepare`
5. Append detailed feedback to `.artifacts.local/regular-evilution-feedback.log`
6. In the PR description, note the evilution result
7. Aim for zero surviving mutants on all new/modified code

### Data Collection

In every PR, include the mutation score in the description:
```
- Evilution: X% (Y/Z mutants killed)
```

After each mutation testing run, append a detailed entry to `.artifacts.local/regular-evilution-feedback.log` including:
- Evilution version (from `bundle exec evilution --version` or gem lockfile)
- Survivors and why each is equivalent, or the spec added to kill it
- What evilution is missing or could improve
- Suggestions for making evilution greater

### Limitations
- Evilution mutates at the file level including DSL code (scopes, validations, `enum` tables); a mutation that makes the
  file fail to load is reported as killed (or as an error when the original file fails to load too), not a survivor
- ERB templates are not mutated — cover them with request and system specs. JS is covered by Stryker, see below
- Scopes, validations and callbacks are subjects: cover them with RSpec + Shoulda Matchers, and run with
  `--no-example-targeting`, since one-liner matchers never name the method under test

### JavaScript: Vitest and Stryker
JS tooling is development only: production JS is served through importmap, with no bundler and no npm packages at
runtime. Install with `npm ci --ignore-scripts`; the Node version is in `.node-version`.

- **Tests**: `npm test` runs `test/javascript/**/*.test.js`, in jsdom; `npm run test:watch` for watch mode. CI runs them
- **Mutation**: `npx stryker run --mutate app/javascript/path/to/file.js`. Always pass `--mutate`: the default covers
  all of `app/javascript`. Add `--incremental` to reuse earlier results. Stryker does not run in CI
- **Report**: `tmp/stryker-report/index.html`
- **Results**: append to `.artifacts.local/regular-evilution-feedback.log`, same rules as evilution, never to GitHub
- Modules under `app/javascript` must stay valid plain ESM, loadable by both the browser and Vitest

### Common Surviving Mutants to Watch For
- Missing boundary/edge case assertions (e.g., `>` vs `>=`)
- Untested return values
- Conditional branches without dedicated test cases
- Method calls whose removal doesn't break any test