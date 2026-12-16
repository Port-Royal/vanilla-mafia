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

  describe "asked for by someone with preferences of their own" do
    let_it_be(:series) { create(:competition, :series) }
    let_it_be(:settings) { create(:broadcast_setting, competition: series) }
    let_it_be(:admin) { create(:user, :admin, locale: "en") }

    before do
      # Already the next day in Kiritimati.
      travel_to Time.utc(2026, 12, 16, 20)
      sign_in admin
      cookies[:tz] = "Pacific/Kiritimati"
      get broadcast_state_path(2)
    end

    it "answers in the site's language and time zone, as the scene's own poll gets it" do
      expect(response.parsed_body["version"]).to eq(I18n.with_locale(:ru) { Time.use_zone("UTC") { BroadcastTable.new(2).version } })
    end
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
