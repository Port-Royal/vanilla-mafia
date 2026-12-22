require "rails_helper"

RSpec.describe Music::DisconnectService do
  let!(:source) { create(:music_source, refresh_token: "1//r") }
  let!(:playlist) { create(:music_playlist, music_source: source) }
  let(:revoke) { stub_request(:post, "https://oauth2.googleapis.com/revoke").with(body: { token: "1//r" }) }

  context "when Google revokes the grant" do
    before do
      revoke.to_return(status: 200, body: "{}")
      described_class.call(source)
    end

    it "revokes the refresh token" do
      expect(revoke).to have_been_requested
    end

    it "deletes the source" do
      expect(MusicSource.exists?(source.id)).to be(false)
    end

    it "deletes its playlists" do
      expect(MusicPlaylist.exists?(playlist.id)).to be(false)
    end
  end

  context "when the revoke fails" do
    before do
      revoke.to_return(status: 503, body: "")
      allow(Rails.logger).to receive(:warn)
      described_class.call(source)
    end

    it "deletes the source all the same" do
      expect(MusicSource.exists?(source.id)).to be(false)
    end

    it "logs the failure" do
      expect(Rails.logger).to have_received(:warn).with({ event: "music.revoke_failed", source_id: source.id, service: "youtube", code: "transient" }.to_json)
    end
  end

  context "when the revoke breaks on a bug" do
    before { allow_any_instance_of(Music::Connector::Youtube).to receive(:revoke).and_raise(ArgumentError) } # rubocop:disable RSpec/AnyInstance

    it "lets the bug through" do
      expect { described_class.call(source) }.to raise_error(ArgumentError)
    end
  end
end
