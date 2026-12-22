require "rails_helper"

RSpec.describe FeatureToggle, type: :model do
  describe "validations" do
    subject { build(:feature_toggle) }

    it { is_expected.to validate_presence_of(:key) }
    it { is_expected.to validate_uniqueness_of(:key) }
    it { is_expected.to validate_inclusion_of(:key).in_array(described_class::KEYS) }

    %w[public_redesign home_hero home_hall_of_fame home_stats home_documents home_whats_new].each do |key|
      context "with the retired #{key} key" do
        subject { build(:feature_toggle, key:) }

        it { is_expected.not_to be_valid }
      end
    end
  end

  describe "KEYS" do
    it "includes announcement toggle keys" do
      expect(described_class::KEYS).to include("toast_whats_new")
    end

    it "includes news autolink players toggle key" do
      expect(described_class::KEYS).to include("news_autolink_players")
    end

    it "includes telegram thread window toggle keys" do
      expect(described_class::KEYS).to include(
        "telegram_thread_window",
        "telegram_thread_window_seconds",
        "telegram_thread_window_strategy"
      )
    end

    it "includes telegram force import toggle keys" do
      expect(described_class::KEYS).to include(
        "telegram_force_import_enabled",
        "telegram_force_import_max_range"
      )
    end

    it "no longer includes the public redesign toggle key" do
      expect(described_class::KEYS).not_to include("public_redesign")
    end

    it "no longer includes the news article length toggle key" do
      expect(described_class::KEYS).not_to include("news_max_article_length")
    end

    it "includes live protocol toggle key" do
      expect(described_class::KEYS).to include("live_protocol")
    end

    it "includes music sync toggle key" do
      expect(described_class::KEYS).to include("music_sync")
    end

    it "includes game breakdown toggle key" do
      expect(described_class::KEYS).to include("game_breakdown")
    end
  end

  describe ".enabled?" do
    context "when toggle exists and is enabled" do
      let!(:toggle) { create(:feature_toggle, key: "require_approval", enabled: true) }

      it "returns true" do
        expect(described_class.enabled?(:require_approval)).to be true
      end
    end

    context "when toggle exists and is disabled" do
      let!(:toggle) { create(:feature_toggle, key: "require_approval", enabled: false) }

      it "returns false" do
        expect(described_class.enabled?(:require_approval)).to be false
      end
    end

    context "when toggle does not exist" do
      it "returns false" do
        expect(described_class.enabled?(:require_approval)).to be false
      end
    end

    it "uses Rails.cache.fetch with the correct key and TTL" do
      cache = instance_double(ActiveSupport::Cache::Store)
      allow(Rails).to receive(:cache).and_return(cache)
      allow(cache).to receive(:fetch)
        .with("feature_toggle/require_approval", expires_in: 5.minutes)
        .and_return(false)

      result = described_class.enabled?(:require_approval)

      expect(cache).to have_received(:fetch)
        .with("feature_toggle/require_approval", expires_in: 5.minutes)
      expect(result).to be false
    end
  end

  describe ".disabled?" do
    context "when toggle exists and is disabled" do
      let!(:toggle) { create(:feature_toggle, key: "home_latest_news", enabled: false) }

      it "returns true" do
        expect(described_class.disabled?(:home_latest_news)).to be true
      end
    end

    context "when toggle exists and is enabled" do
      let!(:toggle) { create(:feature_toggle, key: "home_latest_news", enabled: true) }

      it "returns false" do
        expect(described_class.disabled?(:home_latest_news)).to be false
      end
    end

    context "when toggle does not exist" do
      it "returns false" do
        expect(described_class.disabled?(:home_latest_news)).to be false
      end
    end

    it "uses Rails.cache.fetch with the correct key and TTL" do
      cache = instance_double(ActiveSupport::Cache::Store)
      allow(Rails).to receive(:cache).and_return(cache)
      allow(cache).to receive(:fetch)
        .with("feature_toggle/home_latest_news_disabled", expires_in: 5.minutes)
        .and_return(false)

      result = described_class.disabled?(:home_latest_news)

      expect(cache).to have_received(:fetch)
        .with("feature_toggle/home_latest_news_disabled", expires_in: 5.minutes)
      expect(result).to be false
    end
  end

  describe ".value_for" do
    context "when toggle exists with a value" do
      let!(:toggle) { create(:feature_toggle, key: "news_per_page", value: "10") }

      it "returns the stored value" do
        expect(described_class.value_for("news_per_page")).to eq("10")
      end
    end

    context "when toggle exists without a value" do
      let!(:toggle) { create(:feature_toggle, key: "news_per_page", value: nil) }

      it "returns the default" do
        expect(described_class.value_for("news_per_page", default: "25")).to eq("25")
      end
    end

    context "when toggle exists with empty string value" do
      let!(:toggle) { create(:feature_toggle, key: "news_per_page", value: "") }

      it "returns the default" do
        expect(described_class.value_for("news_per_page", default: "25")).to eq("25")
      end
    end

    context "when toggle does not exist" do
      before { Rails.cache.clear }

      it "returns the default" do
        expect(described_class.value_for("news_per_page", default: "25")).to eq("25")
      end
    end

    it "uses Rails.cache.fetch with the correct key and TTL" do
      cache = instance_double(ActiveSupport::Cache::Store)
      allow(Rails).to receive(:cache).and_return(cache)
      allow(cache).to receive(:fetch)
        .with("feature_toggle/news_per_page_value", expires_in: 5.minutes)
        .and_return("10")

      result = described_class.value_for("news_per_page")

      expect(cache).to have_received(:fetch)
        .with("feature_toggle/news_per_page_value", expires_in: 5.minutes)
      expect(result).to eq("10")
    end
  end

  describe ".cache_key_for" do
    it "returns a namespaced cache key" do
      expect(described_class.cache_key_for("require_approval")).to eq("feature_toggle/require_approval")
    end
  end

  describe "cache invalidation" do
    let!(:toggle) { create(:feature_toggle, key: "require_approval", enabled: true) }

    it "clears both enabled and disabled cache keys on commit" do
      cache = instance_double(ActiveSupport::Cache::Store)
      allow(Rails).to receive(:cache).and_return(cache)
      allow(cache).to receive(:delete)

      toggle.run_callbacks(:commit)

      expect(cache).to have_received(:delete).with("feature_toggle/require_approval")
      expect(cache).to have_received(:delete).with("feature_toggle/require_approval_disabled")
    end
  end
end
