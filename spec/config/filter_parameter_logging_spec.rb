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
end
