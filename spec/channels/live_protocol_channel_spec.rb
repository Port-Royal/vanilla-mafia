require "rails_helper"

RSpec.describe LiveProtocolChannel do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:game) { create(:game) }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }

  describe "#subscribed" do
    context "with a judge" do
      before { stub_connection(current_user: judge) }

      it "streams the game" do
        subscribe(game_id: game.id)

        expect(subscription).to have_stream_for(game)
      end
    end

    context "with a judge while the live protocol is off" do
      before do
        toggle.update!(enabled: false)
        stub_connection(current_user: judge)
      end

      it "rejects the subscription" do
        subscribe(game_id: game.id)

        expect(subscription).to be_rejected
      end
    end

    context "with a signed-in user who is not a judge" do
      before { stub_connection(current_user: create(:user)) }

      it "rejects the subscription" do
        subscribe(game_id: game.id)

        expect(subscription).to be_rejected
      end
    end

    context "without a game id" do
      before { stub_connection(current_user: judge) }

      it "rejects the subscription" do
        subscribe

        expect(subscription).to be_rejected
      end
    end

    context "with nobody signed in" do
      before { stub_connection(current_user: nil) }

      it "rejects the subscription" do
        subscribe(game_id: game.id)

        expect(subscription).to be_rejected
      end
    end

    context "with an unknown game" do
      before { stub_connection(current_user: judge) }

      it "rejects the subscription" do
        subscribe(game_id: -1)

        expect(subscription).to be_rejected
      end
    end
  end

  describe ".journal_changed" do
    context "with a game in progress" do
      it "tells the judges that the journal changed and the game goes on" do
        expect { described_class.journal_changed(game) }
          .to have_broadcasted_to(game).from_channel(described_class).with(scope: "journal", finished: false)
      end
    end

    context "with a finished game" do
      let_it_be(:finished_game) { create(:game, game_number: 2, result: "draw") }

      it "tells the judges that the game is finished" do
        expect { described_class.journal_changed(finished_game) }
          .to have_broadcasted_to(finished_game).from_channel(described_class).with(scope: "journal", finished: true)
      end
    end
  end
end
