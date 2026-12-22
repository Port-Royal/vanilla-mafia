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
    before { allow(oauth).to receive(:revoke) }

    it "revokes nothing" do
      call
      expect(oauth).not_to have_received(:revoke)
    end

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

    before do
      allow(oauth).to receive(:revoke)
      call
    end

    # Google revokes the whole grant of a user and client, so revoking the old token would also kill the new one.
    it "does not revoke the old token" do
      expect(oauth).not_to have_received(:revoke)
    end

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

  context "when the reconnected source has removals waiting" do
    let!(:source) { create(:music_source, :needs_reconnect, user:, account_id: "UCabc") }
    let!(:track) { create(:music_track, music_playlist: create(:music_playlist, music_source: source)) }
    let!(:waiting) { create(:music_removal, user:, music_track: track, next_attempt_at: nil) }
    let!(:scheduled) { create(:music_removal, user:, music_track: track, next_attempt_at: 1.hour.from_now.round) }
    let!(:finished) { create(:music_removal, user:, music_track: track, status: "done", next_attempt_at: nil) }
    let!(:elsewhere) { create(:music_removal, next_attempt_at: nil) }

    it "makes the waiting ones due now" do
      freeze_time do
        call
        expect(waiting.reload.next_attempt_at).to eq(Time.current)
      end
    end

    it "stamps their update" do
      waiting.update_columns(updated_at: 1.day.ago)
      freeze_time do
        call
        expect(waiting.reload.updated_at).to eq(Time.current)
      end
    end

    it "keeps the others as they are" do
      expect { call }.not_to(change { [ scheduled, finished, elsewhere ].map { it.reload.next_attempt_at } })
    end
  end

  context "when another account replaces a source with pending removals" do
    let!(:source) { create(:music_source, :needs_reconnect, user:, account_id: "UCother") }
    let!(:track) { create(:music_track, music_playlist: create(:music_playlist, music_source: source)) }
    let!(:waiting) { create(:music_removal, user:, music_track: track, next_attempt_at: nil) }
    let!(:scheduled) { create(:music_removal, user:, music_track: track, next_attempt_at: 1.hour.from_now) }
    let!(:finished) { create(:music_removal, user:, music_track: track, status: "done", outcome: "removed") }

    before { allow(oauth).to receive(:revoke) }

    it "ends them failed, since the new account cannot edit the old account's playlist" do
      freeze_time do
        call
        expect([ waiting, scheduled ].map { it.reload.slice(:status, :outcome, :next_attempt_at, :completed_at, :updated_at).values })
          .to all(eq([ "failed", "account_replaced", nil, Time.current, Time.current ]))
      end
    end

    it "keeps a finished removal as it is" do
      expect { call }.not_to(change { finished.reload.attributes })
    end

    it "keeps pending removals of other sources" do
      elsewhere = create(:music_removal)
      call
      expect(elsewhere.reload.status).to eq("pending")
    end
  end

  context "when another account of the service is connected" do
    let!(:source) { create(:music_source, user:, account_id: "UCother", refresh_token: "1//other-account") }
    let!(:playlist) { create(:music_playlist, music_source: source) }
    let(:revoke_result) { true }

    before do
      allow(oauth).to receive(:revoke).with("1//other-account") { revoke_result.is_a?(Exception) ? raise(revoke_result) : revoke_result }
      allow(Rails.logger).to receive(:warn)
      call
    end

    it "revokes the old account's grant" do
      expect(oauth).to have_received(:revoke).with("1//other-account")
    end

    context "when that revoke fails" do
      let(:revoke_result) { Music::Connector::Transient.new }

      it "connects the new account all the same" do
        expect(source.reload).to have_attributes(account_id: "UCabc", refresh_token: "1//new-refresh")
      end

      it "logs the failure" do
        expect(Rails.logger).to have_received(:warn)
          .with({ event: "music.revoke_failed", source_id: source.id, service: "youtube", code: "transient" }.to_json)
      end
    end

    context "when that revoke breaks on a bug" do
      let(:revoke_result) { ArgumentError.new("bug") }
      let(:call) { nil }

      it "lets the bug through" do
        expect do
          described_class.call(user:, connector_class: Music::Connector::Youtube, code: "4/c", redirect_uri: "https://site.test/cb")
        end.to raise_error(ArgumentError, "bug")
      end
    end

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

    before { expect { call }.to raise_error(ActiveRecord::RecordInvalid) }

    it "keeps the old account's playlist followed" do
      expect(playlist.reload.unfollowed_at).to be_nil
    end
  end

  context "when the youtube scope was not granted" do
    let(:scopes) { "https://www.googleapis.com/auth/youtube.readonly" }

    it "raises scope_missing" do
      expect { call }.to raise_error(Music::Connector::Error, "scope not granted") { |e| expect(e.code).to eq("scope_missing") }
    end

    context "with the call refused" do
      before { expect { call }.to raise_error(Music::Connector::Error) }

      it "stores nothing" do
        expect(MusicSource.count).to eq(0)
      end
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
