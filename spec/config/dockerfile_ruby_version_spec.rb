require "rails_helper"

RSpec.describe "Dockerfile Ruby version" do
  let(:ruby_version) { Rails.root.join(".ruby-version").read.strip.delete_prefix("ruby-") }
  let(:dockerfile_ruby_version) { Rails.root.join("Dockerfile").read[/^ARG RUBY_VERSION=(\S+)$/, 1] }

  it "builds the production image on the Ruby version from .ruby-version" do
    expect(dockerfile_ruby_version).to eq(ruby_version)
  end
end
