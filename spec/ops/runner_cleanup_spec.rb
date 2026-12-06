require "fileutils"
require "open3"
require "tmpdir"

RSpec.describe "ops/runner_cleanup.sh" do # rubocop:disable RSpec/DescribeClass
  let(:script) { File.expand_path("../../ops/runner_cleanup.sh", __dir__) }
  let(:root) { Dir.mktmpdir("runner-cleanup") }
  let(:stub_bin) { File.join(root, "stub-bin") }
  let(:home) { File.join(root, "home") }
  let(:runner) { File.join(home, "actions-runner") }
  let(:tool) { File.join(runner, "_work/_tool") }
  let(:curl_log) { File.join(root, "curl.log") }
  let(:sleep_log) { File.join(root, "sleep.log") }
  let(:sleeps) { File.exist?(sleep_log) ? File.readlines(sleep_log, chomp: true) : [] }
  let(:busy_flag) { File.join(root, "busy") }
  let(:disk_usage) { "42" }
  let(:extra_env) { {} }
  let(:old_time) { Time.now - (40 * 86_400) }
  let(:env) do
    {
      "PATH" => "#{stub_bin}:#{ENV.fetch('PATH')}",
      "HOME" => home,
      "RUNNER_DIRS" => runner,
      "CACHE_DIRS" => File.join(home, ".npm/_cacache"),
      "ENV_FILE" => File.join(root, "missing.env"),
      "SENTRY_CRON_URL" => "https://o1.ingest.sentry.io/api/2/cron/runner-cleanup/key/",
      "BUSY_WAIT_SECONDS" => "0",
      "BUSY_POLL_SECONDS" => "0",
      "STUB_DISK_USAGE" => disk_usage,
      "STUB_BUSY_FLAG" => busy_flag,
      "STUB_PGREP_COUNT" => File.join(root, "pgrep.count"),
      "STUB_CURL_LOG" => curl_log,
      "STUB_SLEEP_LOG" => sleep_log
    }.merge(extra_env)
  end
  let(:run) { Open3.capture2e(env, "bash", script) }
  let(:output) { run.first }
  let(:exit_status) { run.last.exitstatus }
  let(:curl_calls) { File.exist?(curl_log) ? File.readlines(curl_log, chomp: true) : [] }
  let(:path) { ->(relative) { File.join(runner, relative) } }

  def write_stub(name, body)
    File.write(File.join(stub_bin, name), "#!/usr/bin/env bash\n#{body}\n")
    FileUtils.chmod(0o755, File.join(stub_bin, name))
  end

  def touch(file, mtime: Time.now)
    FileUtils.mkdir_p(File.dirname(file))
    FileUtils.touch(file)
    File.utime(mtime, mtime, file)
  end

  before do
    FileUtils.mkdir_p(stub_bin)
    write_stub("pgrep", <<~SH)
      [ -e "$STUB_BUSY_FLAG" ] && exit 0
      calls=$(( $(cat "$STUB_PGREP_COUNT" 2>/dev/null || echo 0) + 1 ))
      echo "$calls" > "$STUB_PGREP_COUNT"
      [ -n "${STUB_BUSY_AFTER:-}" ] && [ "$calls" -gt "$STUB_BUSY_AFTER" ]
    SH
    write_stub("df", 'printf "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 100 42 58 %s%% /\n" ' \
                     '"$STUB_DISK_USAGE"')
    write_stub("curl", 'printf "%s\n" "$*" >> "$STUB_CURL_LOG"')
    write_stub("sleep", 'printf "%s\n" "$*" >> "$STUB_SLEEP_LOG"')

    %w[2.330.0 2.331.0].each do |version|
      touch(path.("_work/_tool/CodeQL/#{version}/x64/codeql"))
      touch(path.("_work/_tool/CodeQL/#{version}/x64.complete"))
    end
    touch(path.("_work/_tool/CodeQL/2.9.0/x64/codeql"))
    touch(path.("_work/_tool/CodeQL/2.330.0.complete"))
    touch(path.("_work/_tool/CodeQL/2.331.0.complete"))
    touch(path.("_work/_tool/node/20.10.0/x64/bin/node"))
    touch(path.("_work/_temp/leftover/file.sh"))
    touch(path.("_work/_temp/.hidden"))
    touch(path.("externals.2.320.0/node20/bin/node"))
    touch(path.("externals.2.321.0/node20/bin/node"))
    touch(path.("bin.2.320.0/Runner.Worker"))
    touch(path.("bin.2.321.0/Runner.Worker"))
    File.symlink(path.("externals.2.321.0"), path.("externals"))
    File.symlink(path.("bin.2.321.0"), path.("bin"))
    touch(path.("_diag/Runner_old.log"), mtime: old_time)
    touch(path.("_diag/Runner_new.log"))
    touch(File.join(home, ".npm/_cacache/content-v2/old"), mtime: old_time)
    touch(File.join(home, ".npm/_cacache/content-v2/new"))
    touch(File.join(home, ".npm/_cacache/index-v5/aa/old"), mtime: old_time)
  end

  after { FileUtils.remove_entry(root) }

  context "when no runner job is running" do
    before { run }

    it { expect(exit_status).to eq(0) }
    it { expect(File).to exist(path.("_work/_tool/CodeQL/2.331.0/x64/codeql")) }
    it { expect(File).to exist(path.("_work/_tool/CodeQL/2.331.0.complete")) }
    it { expect(File).not_to exist(path.("_work/_tool/CodeQL/2.330.0")) }
    it { expect(File).not_to exist(path.("_work/_tool/CodeQL/2.330.0.complete")) }
    it { expect(File).not_to exist(path.("_work/_tool/CodeQL/2.9.0")) }
    it { expect(File).to exist(path.("_work/_tool/node/20.10.0/x64/bin/node")) }
    it { expect(Dir.children(path.("_work/_temp"))).to be_empty }
    it { expect(File).to exist(path.("externals.2.321.0/node20/bin/node")) }
    it { expect(File).not_to exist(path.("externals.2.320.0")) }
    it { expect(File).to exist(path.("bin.2.321.0/Runner.Worker")) }
    it { expect(File).not_to exist(path.("bin.2.320.0")) }
    it { expect(File).not_to exist(path.("_diag/Runner_old.log")) }
    it { expect(File).to exist(path.("_diag/Runner_new.log")) }
    it { expect(File).not_to exist(File.join(home, ".npm/_cacache/content-v2/old")) }
    it { expect(File).to exist(File.join(home, ".npm/_cacache/content-v2/new")) }
    it { expect(File).not_to exist(File.join(home, ".npm/_cacache/index-v5")) }
    it { expect(curl_calls.size).to eq(2) }
    it { expect(curl_calls.first).to include("-X POST", "\"status\":\"in_progress\"", "\"type\":\"crontab\"") }
    it { expect(curl_calls.first).to include("https://o1.ingest.sentry.io/api/2/cron/runner-cleanup/key/") }
    it { expect(curl_calls.last).to match(/runner-cleanup\/key\/\?check_in_id=[0-9a-f-]{36}&status=ok/) }
    it { expect(curl_calls.first).to match(/runner-cleanup\/key\/\?check_in_id=[0-9a-f-]{36}\z/) }
    it { expect(curl_calls.last[/check_in_id=([0-9a-f-]+)/, 1]).to eq(curl_calls.first[/check_in_id=([0-9a-f-]+)/, 1]) }
    it { expect(output).to include("disk usage on / is 42%") }
  end

  context "when the runner's externals is a plain directory" do
    before do
      File.delete(path.("externals"))
      touch(path.("externals/node20/bin/node"))
      run
    end

    it { expect(File).to exist(path.("externals.2.320.0")) }
    it { expect(File).to exist(path.("externals.2.321.0")) }
  end

  context "when disk usage is above the threshold" do
    let(:disk_usage) { "81" }

    before { run }

    it { expect(exit_status).to eq(1) }
    it { expect(curl_calls.last).to end_with("status=error") }
    it { expect(output).to include("disk usage on / is 81%, above 80%") }
  end

  context "when disk usage cannot be read" do
    let(:disk_usage) { "n/a" }

    before { run }

    it { expect(exit_status).to eq(1) }
    it { expect(curl_calls.last).to end_with("status=error") }
    it { expect(output).to include("could not read disk usage of /") }
  end

  context "when disk usage is exactly at the threshold" do
    let(:disk_usage) { "80" }

    before { run }

    it { expect(curl_calls.last).to end_with("status=ok") }
  end

  context "with a custom threshold" do
    let(:extra_env) { { "DISK_ALERT_PERCENT" => "40" } }

    before { run }

    it { expect(curl_calls.last).to end_with("status=error") }
  end

  context "when a runner job keeps running past the wait" do
    let(:extra_env) { { "BUSY_WAIT_SECONDS" => "3", "BUSY_POLL_SECONDS" => "2" } }

    before do
      FileUtils.touch(busy_flag)
      run
    end

    it { expect(sleeps).to eq(%w[2 2]) }
  end

  context "when the poll interval is not positive" do
    let(:extra_env) { { "BUSY_WAIT_SECONDS" => "2", "BUSY_POLL_SECONDS" => "0" } }

    before do
      FileUtils.touch(busy_flag)
      run
    end

    it { expect(sleeps).to eq(%w[1 1]) }
  end

  context "when a runner job keeps running" do
    before do
      FileUtils.touch(busy_flag)
      run
    end

    it { expect(File).to exist(path.("_work/_tool/CodeQL/2.330.0")) }
    it { expect(File).to exist(path.("_work/_temp/leftover/file.sh")) }
    it { expect(output).to include("Runner.Worker still running, cleanup skipped") }
    it { expect(curl_calls.last).to end_with("status=ok") }
  end

  context "when a runner job starts after the wait" do
    let(:extra_env) { { "STUB_BUSY_AFTER" => "1" } }

    before { run }

    it { expect(File).to exist(path.("_work/_tool/CodeQL/2.330.0")) }
    it { expect(output).to include("Runner.Worker started, #{runner} skipped") }
    it { expect(File).not_to exist(File.join(home, ".npm/_cacache/content-v2/old")) }
  end

  context "when a removal fails" do
    let(:locked) { path.("_work/_temp/leftover") }

    before do
      FileUtils.chmod(0o555, locked)
      run
    end

    after { FileUtils.chmod(0o755, locked) }

    it { expect(exit_status).to eq(1) }
    it { expect(curl_calls.last).to end_with("status=error") }
    it { expect(output).to include("failed to remove #{locked}", "some removals failed") }
  end

  context "with DRY_RUN=1" do
    let(:extra_env) { { "DRY_RUN" => "1" } }

    before do
      FileUtils.mkdir_p(File.join(home, ".npm/_cacache/tmp"))
      run
    end

    it { expect(File).to exist(File.join(home, ".npm/_cacache/tmp")) }

    it { expect(File).to exist(path.("_work/_tool/CodeQL/2.330.0")) }
    it { expect(File).to exist(path.("_work/_temp/leftover/file.sh")) }
    it { expect(File).to exist(path.("_diag/Runner_old.log")) }
    it { expect(output).to include("would remove #{path.('_work/_tool/CodeQL/2.330.0')}") }
  end

  context "without SENTRY_CRON_URL" do
    let(:extra_env) { { "SENTRY_CRON_URL" => "" } }

    before { run }

    it { expect(curl_calls).to be_empty }
    it { expect(exit_status).to eq(0) }
  end

  context "with an env file" do
    let(:env_file) { File.join(root, "cleanup.env") }
    let(:extra_env) { { "ENV_FILE" => env_file, "SENTRY_CRON_URL" => nil } }

    before do
      File.write(env_file, "SENTRY_CRON_URL=https://o9.ingest.sentry.io/api/8/cron/from-file/k/\n")
      run
    end

    it { expect(curl_calls.last).to include("from-file") }

    context "when the environment sets the same variable empty" do
      let(:extra_env) { { "ENV_FILE" => env_file, "SENTRY_CRON_URL" => "" } }

      it { expect(curl_calls).to be_empty }
    end

    context "when the environment sets the same variable" do
      let(:extra_env) { { "ENV_FILE" => env_file, "SENTRY_CRON_URL" => "https://o1.ingest.sentry.io/api/2/cron/from-env/k/" } }

      it { expect(curl_calls.last).to include("from-env") }
    end
  end

  context "with an env file in another format" do
    let(:env_file) { File.join(root, "cleanup.env") }
    let(:pwned) { File.join(root, "pwned") }
    let(:extra_env) { { "ENV_FILE" => env_file, "SENTRY_CRON_URL" => nil } }
    let(:disk_usage) { "50" }

    before do
      File.write(env_file, <<~ENV)
        # comment

          # indented comment
        not a setting
          DISK_ALERT_PERCENT="40"#{"\t"}
        SENTRY_CRON_TIMEZONE='Europe/Helsinki'
        SENTRY_CRON_URL=https://o<org>.ingest.sentry.io/api/<project>/$(touch #{pwned})/
      ENV
      run
    end

    it "applies an indented value with trailing whitespace, without its quotes" do
      expect(exit_status).to eq(1)
    end

    it "applies single-quoted values without the quotes" do
      expect(curl_calls.first).to include('"timezone":"Europe/Helsinki"')
    end

    it "takes values literally" do
      expect(curl_calls.last).to include("https://o<org>.ingest.sentry.io/api/<project>/$(touch #{pwned})/")
    end

    it "runs nothing from the file" do
      expect(File).not_to exist(pwned)
    end

    it "reports the line it ignored" do
      expect(output).to include("ignored line 4 of #{env_file}: not KEY=value")
    end

    it "reports no other line" do
      expect(output).not_to include("ignored line 1 ", "ignored line 2 ", "ignored line 3 ")
    end
  end

  context "with an env file whose last line has no newline" do
    let(:env_file) { File.join(root, "cleanup.env") }
    let(:extra_env) { { "ENV_FILE" => env_file, "SENTRY_CRON_URL" => nil } }

    before do
      File.write(env_file, "SENTRY_CRON_URL=https://o9.ingest.sentry.io/api/8/cron/last-line/k/")
      run
    end

    it { expect(curl_calls.last).to include("last-line") }
  end

  context "when a runner directory does not exist" do
    let(:extra_env) { { "RUNNER_DIRS" => File.join(root, "nope") } }

    before { run }

    it { expect(exit_status).to eq(0) }
  end
end
