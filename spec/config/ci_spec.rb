require "rails_helper"

RSpec.describe "config/ci.rb" do
  # Workflow commands bin/ci runs in another form: GitHub-only output formats, or runner setup a local machine
  # already has (nil). Every other workflow command must appear in config/ci.rb as it is, with its step env.
  let(:local_forms) do
    {
      "bin/brakeman --no-pager --format sarif --output brakeman.sarif" => "bin/brakeman --no-pager",
      "bin/rubocop -f github" => "bin/rubocop",
      "sudo apt-get update && sudo apt-get install --no-install-recommends -y libvips" => nil
    }
  end

  # Env that only serves the GitHub runner: RUBOCOP_CACHE_ROOT points RuboCop's cache at the path actions/cache saves;
  # locally RuboCop's default cache location works.
  let(:runner_only_env) { %w[RUBOCOP_CACHE_ROOT] }

  let(:workflow) { YAML.load_file(Rails.root.join(".github/workflows/ci.yml")) }

  # Each run step with the env it sees on GitHub: workflow env, then job env, then step env.
  let(:workflow_steps) do
    workflow.fetch("jobs").values.flat_map do |job|
      job_env = workflow.fetch("env", {}).merge(job.fetch("env", {}))
      job.fetch("steps").select { |step| step.key?("run") }.map do |step|
        { run: step["run"], env: job_env.merge(step.fetch("env", {})) }
      end
    end
  end

  let(:expected_commands) do
    workflow_steps.filter_map do |step|
      command = local_forms.fetch(step[:run], step[:run])
      next unless command

      # ${{ }} values exist only on GitHub (secrets, hashes); a local run cannot reproduce them.
      env = step[:env].except(*runner_only_env).reject { |_name, value| value.to_s.include?("${{") }
      assignments = env.map { |name, value| "#{name}=#{value}" }
      assignments.empty? ? command : "env #{assignments.join(" ")} #{command}"
    end.uniq # jobs run on separate runners and repeat setup (db:test:prepare); one local run needs it once
  end

  let(:recorder) do
    Class.new do
      def self.commands = @commands ||= []

      def self.run(&block) = new.instance_eval(&block)

      def step(_title, *command) = self.class.commands << command.join(" ")

      def success? = true

      def failure(*) = nil
    end
  end

  let(:local_commands) do
    stub_const("CI", recorder)
    load Rails.root.join("config/ci.rb").to_s
    recorder.commands
  end

  it "runs every command of the GitHub CI workflow" do
    expect(local_commands).to match_array(expected_commands)
  end

  it "does not touch the development database" do
    expect(local_commands).to all(satisfy { |command| !command.match?(/db:(seed|reset|drop|setup)|bin\/setup/) })
  end
end
