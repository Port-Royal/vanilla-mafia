require "rails_helper"

RSpec.describe Music::Connector do
  describe ".classes" do
    it "maps each service to its connector" do
      expect(described_class.classes).to eq("youtube" => Music::Connector::Youtube)
    end
  end

  describe ".services" do
    it "lists the service names" do
      expect(described_class.services).to eq(%w[youtube])
    end
  end

  describe ".for" do
    let(:source) { build(:music_source, service: "youtube") }

    it "builds the connector of the source's service" do
      expect(described_class.for(source)).to be_a(Music::Connector::Youtube).and(have_attributes(source:))
    end

    it "refuses an unknown service" do
      expect { described_class.for(build(:music_source, service: "napster")) }.to raise_error(KeyError)
    end
  end

  describe "value objects" do
    it "describes capabilities" do
      expect(Music::Connector::Capabilities.new(remove: true, isrc: false, duration: true).to_h)
        .to eq(remove: true, isrc: false, duration: true)
    end

    it "orders the capability flags" do
      expect(Music::Connector::Capabilities.members).to eq(%i[remove isrc duration])
    end

    it "describes a playlist of the account" do
      expect(Music::Connector::PlaylistRef.members).to eq(%i[external_id title item_count])
    end

    it "describes an item of a playlist" do
      expect(Music::Connector::Item.members).to eq(%i[key external_id item_ids artist title duration_ms isrc playable])
    end

    it "describes a snapshot" do
      expect(Music::Connector::Snapshot.members).to eq(%i[external_id title items read_at])
    end

    it "describes a removal result" do
      expect(Music::Connector::RemoveResult.members).to eq(%i[outcome removed_item_ids])
    end

    it "describes the connected account" do
      expect(Music::Connector::Account.members).to eq(%i[account_id account_name])
    end

    it "describes an OAuth token" do
      expect(Music::Connector::Token.members).to eq(%i[access_token refresh_token expires_at scopes])
    end
  end

  describe "errors" do
    {
      Music::Connector::Revoked => "revoked",
      Music::Connector::PlaylistNotFound => "playlist_not_found",
      Music::Connector::Forbidden => "forbidden",
      Music::Connector::Transient => "transient",
      Music::Connector::Unsupported => "unsupported"
    }.each do |klass, code|
      it "codes #{klass.name.demodulize} as #{code}" do
        expect(klass.new.code).to eq(code)
      end

      it "makes #{klass.name.demodulize} a connector error" do
        expect(klass.new).to be_a(Music::Connector::Error)
      end
    end

    it "makes the base error a StandardError" do
      expect(Music::Connector::Error.new).to be_a(StandardError)
    end

    it "names the class when no message is given" do
      expect(Music::Connector::Transient.new.message).to eq("Music::Connector::Transient")
    end

    context "with a quota error carrying a message and code" do
      subject(:error) { Music::Connector::QuotaExceeded.new("used up", retry_at: Time.current, code: "daily_quota") }

      it "keeps them" do
        expect([ error.message, error.code ]).to eq([ "used up", "daily_quota" ])
      end
    end

    it "names the class of a quota error without a message" do
      expect(Music::Connector::QuotaExceeded.new(retry_at: Time.current).message).to eq("Music::Connector::QuotaExceeded")
    end

    context "with a rate limit carrying a message and code" do
      subject(:error) { Music::Connector::RateLimited.new("slow down", retry_after: 5, code: "burst") }

      it "keeps them" do
        expect([ error.message, error.code ]).to eq([ "slow down", "burst" ])
      end
    end

    it "names the class of a rate limit without a message" do
      expect(Music::Connector::RateLimited.new(retry_after: 5).message).to eq("Music::Connector::RateLimited")
    end

    it "makes a quota error a connector error" do
      expect(Music::Connector::QuotaExceeded.new(retry_at: Time.current)).to be_a(Music::Connector::Error)
    end

    it "makes a rate limit a connector error" do
      expect(Music::Connector::RateLimited.new(retry_after: 5)).to be_a(Music::Connector::Error)
    end

    it "keeps the quota reset time read-only" do
      expect(Music::Connector::QuotaExceeded.new(retry_at: Time.current)).not_to respond_to(:retry_at=)
    end

    it "keeps the rate limit wait read-only" do
      expect(Music::Connector::RateLimited.new(retry_after: 5)).not_to respond_to(:retry_after=)
    end

    it "takes an explicit code" do
      expect(Music::Connector::Transient.new("loop", code: "incomplete_read").code).to eq("incomplete_read")
    end

    it "keeps the message" do
      expect(Music::Connector::Transient.new("loop", code: "incomplete_read").message).to eq("loop")
    end

    it "codes a plain error as error" do
      expect(Music::Connector::Error.new.code).to eq("error")
    end

    it "carries the quota reset time" do
      expect(Music::Connector::QuotaExceeded.new(retry_at: Time.utc(2026, 12, 23, 8)))
        .to have_attributes(retry_at: Time.utc(2026, 12, 23, 8), code: "quota_exceeded")
    end

    it "carries the rate limit wait" do
      expect(Music::Connector::RateLimited.new(retry_after: 30)).to have_attributes(retry_after: 30, code: "rate_limited")
    end
  end
end
