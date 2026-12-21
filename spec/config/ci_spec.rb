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

  let(:workflow_steps) do
    YAML.load_file(Rails.root.join(".github/workflows/ci.yml"))
      .fetch("jobs").values
      .flat_map { |job| job.fetch("steps") }
      .select { |step| step.key?("run") }
  end

  let(:expected_commands) do
    workflow_steps.filter_map do |step|
      command = local_forms.fetch(step["run"], step["run"])
      next unless command

      env = step.fetch("env", {}).map { |name, value| "#{name}=#{value}" }
      env.empty? ? command : "env #{env.join(" ")} #{command}"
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
