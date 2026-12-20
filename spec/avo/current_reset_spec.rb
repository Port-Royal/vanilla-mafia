# frozen_string_literal: true

require "rails_helper"

# Specs under spec/avo get no inferred type, so rspec-rails does not reset ActiveSupport::CurrentAttributes for them.
# The first example leaves a user in Avo::Current; the second, run right after it, must start without one.
RSpec.describe Avo::Current, order: :defined do
  let_it_be(:admin) { create(:user, :admin) }

  it "lets an example set the current user" do
    described_class.user = admin

    expect(described_class.user).to eq(admin)
  end

  it "starts the next example without a current user" do
    expect(described_class.user).to be_nil
  end
end
