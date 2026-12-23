require "rails_helper"

RSpec.describe "config/initializers/rack_attack.rb" do
  let(:initializer) { Rails.root.join("config/initializers/rack_attack.rb") }

  before do
    allow(Rails.env).to receive(:production?).and_return(production)
    allow(RackAttackConfig).to receive(:install!)
    load initializer
  end

  context "when in production" do
    let(:production) { true }

    it { expect(RackAttackConfig).to have_received(:install!).with(Rails.application.config.middleware) }
  end

  context "when not in production" do
    let(:production) { false }

    it { expect(RackAttackConfig).not_to have_received(:install!) }
  end
end
