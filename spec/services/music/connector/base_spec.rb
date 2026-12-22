require "rails_helper"

RSpec.describe Music::Connector::Base do
  let(:oauth) { instance_double(Music::GoogleOauth) }
  let(:connector_class) do
    test_oauth = oauth
    Class.new(described_class) do
      define_singleton_method(:oauth) { test_oauth }
      define_singleton_method(:capabilities) { Music::Connector::Capabilities.new(remove: false, isrc: false, duration: false) }

      # Calls the block as an API request would, with the token the connector holds.
      def call_api(&) = authorized(&)
    end
  end
  let(:connector) { connector_class.new(source) }

  describe "abstract interface" do
    let(:source) { build(:music_source) }
    let(:connector) { described_class.new(source) }

    it "keeps the source" do
      expect(connector.source).to eq(source)
    end

    it "does not let the source be swapped" do
      expect(connector).not_to respond_to(:source=)
    end

    %i[service capabilities oauth scope].each do |name|
      it "leaves .#{name} to the service" do
        expect { described_class.public_send(name) }.to raise_error(NotImplementedError)
      end
    end

    %i[track_url playlist_url].each do |name|
      it "leaves .#{name} to the service" do
        expect { described_class.public_send(name, "id") }.to raise_error(NotImplementedError)
      end
    end

    it "leaves #list_playlists to the service" do
      expect { connector.list_playlists }.to raise_error(NotImplementedError)
    end

    it "leaves #read_playlist to the service" do
      expect { connector.read_playlist("PL1") }.to raise_error(NotImplementedError)
    end

    it "leaves #account to the service" do
      expect { connector.account }.to raise_error(NotImplementedError)
    end
  end

  describe "#remove" do
    let(:source) { build(:music_source) }

    it "raises Unsupported when the service cannot remove" do
      expect { connector.remove("PL1", nil) }.to raise_error(Music::Connector::Unsupported)
    end

    context "when the service can remove" do
      let(:removing_class) do
        Class.new(described_class) do
          define_singleton_method(:capabilities) { Music::Connector::Capabilities.new(remove: true, isrc: false, duration: false) }
        end
      end

      it "leaves the removal to the service" do
        expect { removing_class.new(source).remove("PL1", nil) }.to raise_error(NotImplementedError)
      end

      context "with the service's removal" do
        let(:implementing_class) do
          Class.new(removing_class) do
            def remove_track(playlist_external_id, track) = [ playlist_external_id, track ]
          end
        end

        it "hands it the playlist and the track" do
          expect(implementing_class.new(source).remove("PL1", :track)).to eq([ "PL1", :track ])
        end
      end
    end
  end

  describe "#revoke" do
    let(:source) { build(:music_source, refresh_token: "1//r") }

    before { allow(oauth).to receive(:revoke).and_return(true) }

    it "revokes the refresh token at the service" do
      connector.revoke
      expect(oauth).to have_received(:revoke).with("1//r")
    end
  end

  describe "token refresh" do
    let(:fresh) { Music::Connector::Token.new(access_token: "ya29.new", refresh_token: nil, expires_at: 1.hour.from_now, scopes: "s") }

    before { allow(oauth).to receive(:refresh).and_return(fresh) }

    context "when the access token is good for more than a minute" do
      let(:source) { create(:music_source, access_token: "ya29.old", access_token_expires_at: 61.seconds.from_now) }

      it "uses it" do
        expect(connector.call_api { |token| token }).to eq("ya29.old")
      end

      it "does not refresh" do
        connector.call_api { |token| token }
        expect(oauth).not_to have_received(:refresh)
      end
    end

    context "when the access token expires within a minute" do
      let(:source) { create(:music_source, access_token: "ya29.old", access_token_expires_at: 59.seconds.from_now, refresh_token: "1//r") }

      it "calls with a refreshed token" do
        expect(connector.call_api { |token| token }).to eq("ya29.new")
      end

      it "refreshes with the refresh token" do
        connector.call_api { |token| token }
        expect(oauth).to have_received(:refresh).with("1//r")
      end

      it "saves the new access token and its expiry" do
        connector.call_api { |token| token }
        expect(source.reload).to have_attributes(access_token: "ya29.new", access_token_expires_at: be_within(1.second).of(fresh.expires_at))
      end

      it "keeps the refresh token when Google sends none" do
        connector.call_api { |token| token }
        expect(source.reload.refresh_token).to eq("1//r")
      end
    end

    context "when the access token expires in exactly a minute" do
      let(:source) { create(:music_source, access_token: "ya29.old", access_token_expires_at: 1.minute.from_now) }

      it "refreshes" do
        freeze_time { expect(connector.call_api { |token| token }).to eq("ya29.new") }
      end
    end

    context "when Google rotates the refresh token" do
      let(:fresh) { Music::Connector::Token.new(access_token: "ya29.new", refresh_token: "1//rotated", expires_at: 1.hour.from_now, scopes: "s") }
      let(:source) { create(:music_source, access_token_expires_at: 1.second.from_now) }

      it "saves the new refresh token" do
        connector.call_api { |token| token }
        expect(source.reload.refresh_token).to eq("1//rotated")
      end
    end

    context "without a known expiry" do
      let(:source) { create(:music_source, access_token: "ya29.old", access_token_expires_at: nil) }

      it "refreshes" do
        expect(connector.call_api { |token| token }).to eq("ya29.new")
      end
    end

    context "without an access token" do
      let(:source) { create(:music_source, access_token: nil, access_token_expires_at: 1.hour.from_now) }

      it "refreshes" do
        expect(connector.call_api { |token| token }).to eq("ya29.new")
      end
    end

    context "when Google sends an empty refresh token" do
      let(:fresh) { Music::Connector::Token.new(access_token: "ya29.new", refresh_token: "", expires_at: 1.hour.from_now, scopes: "s") }
      let(:source) { create(:music_source, access_token_expires_at: nil, refresh_token: "1//r") }

      it "keeps the stored one" do
        connector.call_api { |token| token }
        expect(source.reload.refresh_token).to eq("1//r")
      end
    end

    context "when the source is not saved yet" do
      let(:source) { build(:music_source, access_token_expires_at: nil) }

      it "keeps the new token on the record" do
        connector.call_api { |token| token }
        expect(source.access_token).to eq("ya29.new")
      end

      it "does not save the record" do
        connector.call_api { |token| token }
        expect(source).to be_new_record
      end
    end

    context "when the refresh is refused" do
      let(:source) { create(:music_source, access_token_expires_at: nil) }

      before { allow(oauth).to receive(:refresh).and_raise(Music::Connector::Revoked) }

      it "raises Revoked" do
        expect { connector.call_api { |token| token } }.to raise_error(Music::Connector::Revoked)
      end
    end
  end

  describe "a 401 from the service" do
    let(:source) { create(:music_source, access_token: "ya29.old", access_token_expires_at: 1.hour.from_now) }
    let(:fresh) { Music::Connector::Token.new(access_token: "ya29.new", refresh_token: nil, expires_at: 1.hour.from_now, scopes: "s") }
    let(:seen) { [] }

    before { allow(oauth).to receive(:refresh).and_return(fresh) }

    context "when the refreshed token works" do
      let(:call) do
        connector.call_api do |token|
          seen << token
          raise described_class::Unauthorized if token == "ya29.old"

          "answer"
        end
      end

      it "refreshes once and calls again" do
        expect(call).to eq("answer")
      end

      it "calls with the old token, then the new one" do
        call
        expect(seen).to eq(%w[ya29.old ya29.new])
      end
    end

    context "when the call fails otherwise" do
      let(:call) { connector.call_api { raise Music::Connector::Transient } }

      it "lets the error through" do
        expect { call }.to raise_error(Music::Connector::Transient)
      end

      context "with the call made" do
        before { expect { call }.to raise_error(Music::Connector::Transient) }

        it "does not refresh" do
          expect(oauth).not_to have_received(:refresh)
        end
      end
    end

    context "when the call after the refresh fails otherwise" do
      let(:call) do
        connector.call_api do |token|
          raise described_class::Unauthorized if token == "ya29.old"

          raise Music::Connector::Transient
        end
      end

      it "lets the error through" do
        expect { call }.to raise_error(Music::Connector::Transient)
      end
    end

    context "when the service answers 401 after the refresh too" do
      let(:call) do
        connector.call_api do |token|
          seen << token
          raise described_class::Unauthorized
        end
      end

      it "raises Revoked" do
        expect { call }.to raise_error(Music::Connector::Revoked, "unauthorized after a refresh")
      end

      context "with the call made" do
        before { expect { call }.to raise_error(Music::Connector::Revoked) }

        it "tries twice" do
          expect(seen).to eq(%w[ya29.old ya29.new])
        end
      end
    end
  end
end
