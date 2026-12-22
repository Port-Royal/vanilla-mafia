require "rails_helper"

RSpec.describe Music::ProfilePanel, :youtube_oauth do
  let_it_be(:judge) { create(:user, :judge) }
  let(:panel) { described_class.build(judge) }
  let(:list_url) { "https://www.googleapis.com/youtube/v3/playlists?part=snippet,contentDetails&mine=true&maxResults=50" }
  let(:list_response) { { status: 200, body: { items: [ { id: "PL1", snippet: { title: "А" }, contentDetails: { itemCount: 2 } } ] }.to_json } }

  before do
    create(:feature_toggle, key: "music_sync", enabled: true)
    stub_request(:get, list_url).to_return(list_response)
  end

  it "exposes its parts read-only" do
    expect(panel).not_to respond_to(:source=, :playlists=, :playlists_error=)
  end

  context "when nothing is connected" do
    it "is disconnected" do
      expect(panel.state).to eq(:disconnected)
    end

    it "has no playlists" do
      expect(panel.playlists).to eq([])
    end
  end

  context "when the source needs a reconnect" do
    before { create(:music_source, :needs_reconnect, user: judge) }

    it "has no playlists" do
      expect(panel.playlists).to eq([])
    end
  end

  context "when a playlist is followed" do
    let!(:source) { create(:music_source, user: judge) }

    before { create(:music_playlist, music_source: source, external_id: "PL0") }

    it "loads the followed playlist with the source" do
      expect(panel.source.association(:followed_playlist)).to be_loaded
    end

    it "lists the account's playlists" do
      expect(panel.playlists.map(&:external_id)).to eq(%w[PL1])
    end
  end

  context "when YouTube fails" do
    let(:list_response) { { status: 503, body: "" } }

    before { create(:music_source, user: judge) }

    it "keeps the error code" do
      expect(panel.playlists_error).to eq("transient")
    end
  end

  context "when the grant is gone" do
    let!(:source) { create(:music_source, user: judge, access_token_expires_at: nil) }

    before do
      stub_request(:post, "https://oauth2.googleapis.com/token").to_return(status: 400, body: { error: "invalid_grant" }.to_json)
    end

    it "stores the error code on the source" do
      panel
      expect(source.reload.last_error).to eq("revoked")
    end

    it "asks for a reconnect" do
      expect(panel.state).to eq(:needs_reconnect)
    end
  end

  context "when listing breaks on a bug" do
    before do
      create(:music_source, user: judge)
      allow_any_instance_of(Music::Connector::Youtube).to receive(:list_playlists).and_raise(ArgumentError) # rubocop:disable RSpec/AnyInstance
    end

    it "lets the bug through" do
      expect { panel }.to raise_error(ArgumentError)
    end
  end
end
