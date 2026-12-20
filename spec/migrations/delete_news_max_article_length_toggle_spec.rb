# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261220130000_delete_news_max_article_length_toggle"

RSpec.describe DeleteNewsMaxArticleLengthToggle do
  let(:migration) { described_class.new }

  describe "#up" do
    let_it_be(:other_toggle) { create(:feature_toggle, key: "news_per_page", enabled: true, value: "10") }

    before do
      # The key is no longer valid, so the row is written the way old data looks.
      FeatureToggle.insert_all!([
        { key: "news_max_article_length", enabled: true, value: "300", created_at: Time.current, updated_at: Time.current }
      ])
      ActiveRecord::Migration.suppress_messages { migration.migrate(:up) }
    end

    it "deletes the news article length toggle" do
      expect(FeatureToggle.where(key: "news_max_article_length")).to be_empty
    end

    it "keeps the other toggles" do
      expect(FeatureToggle.exists?(other_toggle.id)).to be true
    end
  end

  describe "#down" do
    it "refuses to roll back" do
      expect { ActiveRecord::Migration.suppress_messages { migration.migrate(:down) } }.to raise_error(ActiveRecord::IrreversibleMigration)
    end
  end
end
