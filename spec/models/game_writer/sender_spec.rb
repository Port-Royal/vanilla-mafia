require "rails_helper"

RSpec.describe GameWriter::Sender do
  let_it_be(:user) { create(:user) }
  let_it_be(:token) { create(:api_token, user:) }

  describe ".api" do
    it "is the token, as its user" do
      expect(described_class.api(token).to_h).to eq(user:, api_token: token, web_id: nil)
    end
  end

  describe ".web" do
    it "is the browser's id, as the signed-in user" do
      expect(described_class.web(user, "w1").to_h).to eq(user:, api_token: nil, web_id: "w1")
    end
  end
end
