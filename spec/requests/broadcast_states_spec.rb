require "rails_helper"

RSpec.describe "Broadcast table state" do
  let_it_be(:style) { create(:broadcast_style, :fallback) }

  describe "GET /broadcast/tables/:number/state.json" do
    before { get broadcast_state_path(2) }

    it { expect(response).to have_http_status(:ok) }
    it { expect(response.media_type).to eq("application/json") }
    it { expect(response.parsed_body).to eq("version" => BroadcastTable.new(2).version) }

    it "answers the sandboxed scenes, which have no origin" do
      expect(response.headers["Access-Control-Allow-Origin"]).to eq("*")
    end

    it { expect(response.headers["Cache-Control"]).to eq("no-store") }
  end

  describe "after the judge at the table changes" do
    let_it_be(:game) { create(:game, table_number: 2, played_on: Date.current, judge: "Маринад") }

    let!(:version) { BroadcastTable.new(2).version }

    before do
      game.update!(judge: "Другой судья")
      get broadcast_state_path(2)
    end

    it { expect(response.parsed_body["version"]).not_to eq(version) }
  end
end
