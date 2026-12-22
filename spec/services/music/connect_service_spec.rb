require "rails_helper"

RSpec.describe Music::ConnectService do
  let_it_be(:user) { create(:user, :judge) }
  let(:oauth) { instance_double(Music::GoogleOauth) }
  let(:scopes) { "https://www.googleapis.com/auth/youtube" }
  let(:refresh_token) { "1//new-refresh" }
  let(:token) do
    Music::Connector::Token.new(access_token: "ya29.new", refresh_token:, expires_at: 1.hour.from_now.change(usec: 0), scopes:)
  end
  let(:channel) { { id: "UCabc", snippet: { title: "Ведущий Иван" } } }
  let(:call) { described_class.call(user:, connector_class: Music::Connector::Youtube, code: "4/c", redirect_uri: "https://site.test/cb") }

  before do
    allow(Music::Connector::Youtube).to receive(:oauth).and_return(oauth)
    allow(oauth).to receive(:exchange_code).with("4/c", redirect_uri: "https://site.test/cb").and_return(token)
    stub_request(:get, "https://www.googleapis.com/youtube/v3/channels?part=snippet&mine=true")
      .with(headers: { "Authorization" => "Bearer ya29.new" })
      .to_return(status: 200, body: { items: [ channel ] }.to_json)
  end

  context "when the user has no source" do
    it "creates one" do
      expect { call }.to change { user.music_sources.count }.from(0).to(1)
    end

    it "stores the account, tokens and scopes" do
      expect(call.reload).to have_attributes(
        service: "youtube", account_id: "UCabc", account_name: "Ведущий Иван", access_token: "ya29.new",
        refresh_token: "1//new-refresh", access_token_expires_at: token.expires_at, scopes:, state: "active"
      )
    end
  end

  context "when the same account needs a reconnect" do
    let!(:source) do
      create(:music_source, :needs_reconnect, user:, account_id: "UCabc", account_name: "Старое имя", refresh_token: "1//old")
    end
    let!(:playlist) { create(:music_playlist, music_source: source) }

    before { call }

    it "reuses the source" do
      expect(user.music_sources.sole).to eq(source)
    end

    it "makes it active again" do
      expect(source.reload).to have_attributes(state: "active", last_error: nil, refresh_token: "1//new-refresh", account_name: "Ведущий Иван")
    end

    it "keeps the followed playlist" do
      expect(playlist.reload.unfollowed_at).to be_nil
    end
  end

  context "when another account of the service is connected" do
    let!(:source) { create(:music_source, user:, account_id: "UCother") }
    let!(:playlist) { create(:music_playlist, music_source: source) }

    before { call }

    it "replaces the account on the same source" do
      expect(source.reload.account_id).to eq("UCabc")
    end

    it "unfollows the old account's playlist" do
      expect(playlist.reload.unfollowed_at).to be_present
    end
  end

  context "when the channel has no id" do
    let(:channel) { { id: "", snippet: { title: "Без канала" } } }
    let!(:source) { create(:music_source, user:, account_id: "UCother") }
    let!(:playlist) { create(:music_playlist, music_source: source) }

    it "refuses it" do
      expect { call }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "keeps the old account's playlist followed" do
      call
    rescue ActiveRecord::RecordInvalid
      expect(playlist.reload.unfollowed_at).to be_nil
    end
  end

  context "when the youtube scope was not granted" do
    let(:scopes) { "https://www.googleapis.com/auth/youtube.readonly" }

    it "raises scope_missing" do
      expect { call }.to raise_error(Music::Connector::Error, "scope not granted") { |e| expect(e.code).to eq("scope_missing") }
    end

    it "stores nothing" do
      call
    rescue Music::Connector::Error
      expect(MusicSource.count).to eq(0)
    end
  end

  context "when the scope is granted among others" do
    let(:scopes) { "openid https://www.googleapis.com/auth/youtube" }

    it "connects" do
      expect(call).to be_persisted
    end
  end

  context "when Google gives no refresh token" do
    let(:refresh_token) { nil }

    it "raises no_refresh_token" do
      expect { call }.to raise_error(Music::Connector::Error, "no refresh token") { |e| expect(e.code).to eq("no_refresh_token") }
    end
  end
end
