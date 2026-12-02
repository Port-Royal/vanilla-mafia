require "rails_helper"

RSpec.describe Api::V1::BaseController do
  controller(described_class) do
    def index
      raise ActiveRecord::RecordNotFound
    end

    def create
      params.expect(game: [ :name ])
      head :no_content
    end
  end

  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:token) { create(:api_token, user: judge) }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:json) { response.parsed_body }

  before { request.headers["Authorization"] = "Bearer #{token.value}" }

  context "when an action does not find a record" do
    before { get :index }

    it "answers 404" do
      expect(response).to have_http_status(:not_found)
    end

    it "returns the not_found error envelope" do
      expect(json).to eq("error" => { "code" => "not_found", "message" => "Not found", "details" => {} })
    end
  end

  context "when a required parameter is missing" do
    before { post :create, params: { other: "x" }, as: :json }

    it "answers 400" do
      expect(response).to have_http_status(:bad_request)
    end

    it "returns the bad_request error envelope" do
      expect(json).to eq("error" => { "code" => "bad_request", "message" => "Missing or malformed parameters", "details" => {} })
    end
  end

  context "when the required parameter is present" do
    before { post :create, params: { game: { name: "x" } }, as: :json }

    it "runs the action" do
      expect(response).to have_http_status(:no_content)
    end
  end
end
