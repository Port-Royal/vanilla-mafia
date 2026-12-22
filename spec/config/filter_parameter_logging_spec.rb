require "rails_helper"

RSpec.describe "Filtered parameters" do
  let(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

  it "filters the Authorization header out of the request env" do
    expect(filter.filter("HTTP_AUTHORIZATION" => "Bearer vm_pat_secret")).to eq("HTTP_AUTHORIZATION" => "[FILTERED]")
  end

  it "filters a token parameter" do
    expect(filter.filter("token" => "vm_pat_secret")).to eq("token" => "[FILTERED]")
  end

  it "filters the token digest" do
    expect(filter.filter("token_digest" => "abc")).to eq("token_digest" => "[FILTERED]")
  end

  it "filters the OAuth callback code" do
    expect(filter.filter("code" => "4/0Ab-secret")).to eq("code" => "[FILTERED]")
  end

  it "filters the OAuth callback state" do
    expect(filter.filter("state" => "xyz")).to eq("state" => "[FILTERED]")
  end

  it "keeps parameters that only contain code" do
    expect(filter.filter("role_code" => "sheriff")).to eq("role_code" => "sheriff")
  end

  it "keeps parameters that only contain state" do
    expect(filter.filter("game_state" => "running")).to eq("game_state" => "running")
  end

  it "keeps code columns readable in model inspection" do
    expect(Role.new(code: "sheriff").inspect).to include('code: "sheriff"')
  end
end
