# The contract every Music::Connector meets (design spec, "Connectors"). The including group defines:
# - `connector`: an instance of the described class whose access token is good for an hour;
# - `stub_read(playlist_id, entries)`: the service answers a complete read of the playlist, over at least two pages
#   when there are two entries or more; entries are `[item_id, external_id]` pairs in playlist order;
# - `stub_failed_page(playlist_id)`: the first page answers and promises another, the next one fails with a 5xx;
# - `stub_removal(item_id, gone:)`: the service removes the item, or answers that it is gone already;
# - `stub_unauthorized`: every call to the service answers 401.
RSpec.shared_examples "a music connector" do
  let(:contract_oauth) { instance_double(described_class.oauth.class) }
  let(:removal_track) { Music::Connector::Item.new(key: "#{described_class.service}:v1", external_id: "v1", item_ids: %w[i1 i2], artist: nil, title: "A", duration_ms: nil, isrc: nil, playable: true) }

  def contract_key(external_id) = "#{described_class.service}:#{external_id}"

  describe "#read_playlist (contract)" do
    context "with items over several pages" do
      before { stub_read("PLc", [ %w[i1 v1], %w[i2 v2], %w[i3 v3] ]) }

      it "returns every item in playlist order" do
        expect(connector.read_playlist("PLc").items.map(&:key)).to eq([ contract_key("v1"), contract_key("v2"), contract_key("v3") ])
      end

      it "names the playlist it read" do
        expect(connector.read_playlist("PLc").external_id).to eq("PLc")
      end
    end

    context "with the same track twice" do
      before { stub_read("PLc", [ %w[i1 v1], %w[i2 v2], %w[i3 v1] ]) }

      it "returns one item per key with every item id" do
        expect(connector.read_playlist("PLc").items.map { [ _1.key, _1.item_ids ] }).to eq([ [ contract_key("v1"), %w[i1 i3] ], [ contract_key("v2"), %w[i2] ] ])
      end
    end

    context "with an empty playlist" do
      before { stub_read("PLc", []) }

      it "returns a complete, empty read" do
        expect(connector.read_playlist("PLc").items).to eq([])
      end
    end

    context "when a page fails" do
      before { stub_failed_page("PLc") }

      it "raises Transient instead of returning a partial list" do
        expect { connector.read_playlist("PLc") }.to raise_error(Music::Connector::Transient) { |e| expect(e.code).to eq("incomplete_read") }
      end
    end
  end

  describe "#remove (contract)" do
    context "when every occurrence is there" do
      before do
        stub_removal("i1", gone: false)
        stub_removal("i2", gone: false)
      end

      it "removes them all" do
        expect(connector.remove("PLc", removal_track)).to eq(Music::Connector::RemoveResult.new(outcome: :removed, removed_item_ids: %w[i1 i2]))
      end
    end

    context "when one occurrence is gone already" do
      before do
        stub_removal("i1", gone: true)
        stub_removal("i2", gone: false)
      end

      it "reports what it removed" do
        expect(connector.remove("PLc", removal_track)).to eq(Music::Connector::RemoveResult.new(outcome: :removed, removed_item_ids: %w[i2]))
      end
    end

    context "when every occurrence is gone already" do
      before do
        stub_removal("i1", gone: true)
        stub_removal("i2", gone: true)
      end

      it "succeeds as already gone" do
        expect(connector.remove("PLc", removal_track)).to eq(Music::Connector::RemoveResult.new(outcome: :already_gone, removed_item_ids: []))
      end
    end

    context "when the service cannot remove" do
      before do
        allow(described_class).to receive(:capabilities).and_return(Music::Connector::Capabilities.new(remove: false, isrc: false, duration: false))
        stub_removal("i1", gone: false)
      end

      it "raises Unsupported without calling the service" do
        expect { connector.remove("PLc", removal_track) }.to raise_error(Music::Connector::Unsupported)
        expect(a_request(:any, //)).not_to have_been_made
      end
    end
  end

  describe "a refused token (contract)" do
    before do
      allow(described_class).to receive(:oauth).and_return(contract_oauth)
      stub_unauthorized
    end

    context "when the refresh is refused" do
      before { allow(contract_oauth).to receive(:refresh).and_raise(Music::Connector::Revoked) }

      it "raises Revoked on a read" do
        expect { connector.read_playlist("PLc") }.to raise_error(Music::Connector::Revoked)
      end

      it "raises Revoked on a removal" do
        expect { connector.remove("PLc", removal_track) }.to raise_error(Music::Connector::Revoked)
      end
    end

    context "when the refreshed token is refused too" do
      before do
        allow(contract_oauth).to receive(:refresh)
          .and_return(Music::Connector::Token.new(access_token: "refreshed", refresh_token: nil, expires_at: 1.hour.from_now, scopes: "s"))
      end

      it "raises Revoked" do
        expect { connector.read_playlist("PLc") }.to raise_error(Music::Connector::Revoked)
      end
    end
  end
end
