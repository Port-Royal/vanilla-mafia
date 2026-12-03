require "rails_helper"

RSpec.describe ApiTokensHelper, type: :helper do
  describe "#api_token_status" do
    let(:now) { Time.utc(2026, 12, 2, 20, 30) }
    let(:created_at) { Time.utc(2026, 11, 28, 10, 0) }
    let(:last_used_at) { nil }
    let(:token) { build_stubbed(:api_token, created_at:, last_used_at:) }
    let(:format) { "european_24h" }
    let(:zone) { "UTC" }

    around do |example|
      Current.set(datetime_format: format, time_zone: zone) do
        travel_to(now) { example.run }
      end
    end

    context "when the token was never used" do
      it "shows the creation date and no use" do
        expect(helper.api_token_status(token)).to eq("Создан 28.11.2026 · Не использовался")
      end
    end

    context "when the token was created today" do
      let(:created_at) { Time.utc(2026, 12, 2, 0, 0) }

      it "says it was created today" do
        expect(helper.api_token_status(token)).to eq("Создан сегодня · Не использовался")
      end
    end

    context "when the token was used today" do
      let(:last_used_at) { Time.utc(2026, 12, 2, 18, 4) }

      it "shows the time of today" do
        expect(helper.api_token_status(token)).to eq("Создан 28.11.2026 · Использован сегодня в 18:04")
      end
    end

    context "when the token was used before today" do
      let(:last_used_at) { Time.utc(2026, 12, 1, 23, 59) }

      it "shows the date and time" do
        expect(helper.api_token_status(token)).to eq("Создан 28.11.2026 · Использован 01.12.2026 23:59")
      end
    end

    context "when the user's day has not turned yet in their zone" do
      let(:zone) { "America/New_York" }
      let(:now) { Time.utc(2026, 12, 3, 2, 0) }
      let(:last_used_at) { Time.utc(2026, 12, 2, 18, 4) }

      it "counts today in the user's zone" do
        expect(helper.api_token_status(token)).to eq("Создан 28.11.2026 · Использован сегодня в 13:04")
      end
    end

    context "with the us_12h format" do
      let(:format) { "us_12h" }
      let(:last_used_at) { Time.utc(2026, 12, 2, 18, 4) }

      it "uses the user's format" do
        expect(helper.api_token_status(token)).to eq("Создан 11/28/2026 · Использован сегодня в 6:04 PM")
      end
    end

    context "with the English locale" do
      let(:last_used_at) { Time.utc(2026, 12, 2, 18, 4) }

      around { |example| I18n.with_locale(:en) { example.run } }

      it "translates the line" do
        expect(helper.api_token_status(token)).to eq("Created 28.11.2026 · Used today at 18:04")
      end
    end
  end
end
