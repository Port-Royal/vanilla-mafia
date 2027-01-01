require "rails_helper"

RSpec.describe BroadcastGameStateService do
  let(:sent) { [] }

  before do
    [ GameProtocolChannel, LiveProtocolChannel ].each do |channel|
      allow(channel).to receive(:broadcast_to) { |target, payload| sent << [ channel, target, payload ] }
    end
    described_class.call(game:, was_in_progress:, roles_were_public:)
  end

  context "when the game has finished" do
    let_it_be(:game) { create(:game, hide_roles: true, result: "draw") }
    let(:was_in_progress) { true }
    let(:roles_were_public) { false }

    it "sends the phase, the journal signal, then the roles" do
      expect(sent).to match([
        [ GameProtocolChannel, game, { scope: "phase", phase: "finished" } ],
        [ LiveProtocolChannel, game, hash_including(scope: "journal") ],
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "0" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ])
    end
  end

  context "when only the roles of a running game have been hidden" do
    let_it_be(:game) { create(:game, hide_roles: true) }
    let(:was_in_progress) { true }
    let(:roles_were_public) { true }

    it "hides the roles and empties the checks" do
      expect(sent).to eq([
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "1" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ])
    end
  end

  context "when nothing has changed" do
    let_it_be(:game) { create(:game, hide_roles: true) }
    let(:was_in_progress) { true }
    let(:roles_were_public) { false }

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  # `game` is the record the request saved; `stored` is what another request has left in the database since it loaded it.
  context "when another request has changed the game meanwhile" do
    let(:game) { create(:game, **loaded).tap { |game| Game.where(id: game.id).update_all(stored) } }
    let(:hide_signal) do
      [
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "1" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ]
    end
    let(:reveal_signal) do
      [
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "0" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ]
    end

    context "when it hid the roles of a game this one set back in progress" do
      let(:loaded) { { result: "in_progress", hide_roles: false } }
      let(:stored) { { hide_roles: true } }
      let(:was_in_progress) { false }
      let(:roles_were_public) { true }

      it "sends the phase, the journal signal, then hides the roles" do
        expect(sent).to match([
          [ GameProtocolChannel, game, hash_including(scope: "phase") ],
          [ LiveProtocolChannel, game, { scope: "journal", finished: false } ],
          *hide_signal
        ])
      end
    end

    context "when it hid the roles this one revealed" do
      let(:loaded) { { result: "in_progress", hide_roles: false } }
      let(:stored) { { hide_roles: true } }
      let(:was_in_progress) { true }
      let(:roles_were_public) { false }

      it "hides the roles and never sends them" do
        expect(sent).to eq(hide_signal)
      end
    end

    context "when it set the game this one finished back in progress" do
      let(:loaded) { { result: "draw", hide_roles: true } }
      let(:stored) { { result: "in_progress" } }
      let(:was_in_progress) { true }
      let(:roles_were_public) { false }

      it "sends no phase and hides the roles" do
        expect(sent).to eq(hide_signal)
      end
    end

    # The other request told the overlay to hide the roles; this one loaded the finished game, so its own before and
    # after are both public.
    context "when it set a finished game back in progress and this one switched hiding off" do
      let(:loaded) { { result: "draw", hide_roles: false } }
      let(:stored) { { result: "in_progress" } }
      let(:was_in_progress) { false }
      let(:roles_were_public) { true }

      it "sends the phase, the journal signal, then the roles" do
        expect(sent).to match([
          [ GameProtocolChannel, game, hash_including(scope: "phase") ],
          [ LiveProtocolChannel, game, { scope: "journal", finished: false } ],
          *reveal_signal
        ])
      end
    end
  end

  context "when the saved game is checked against the stored one" do
    let(:game) { create(:game, result: "draw").tap { |game| Game.where(id: game.id).update_all(result: "in_progress", hide_roles: true) } }
    let(:was_in_progress) { true }
    let(:roles_were_public) { true }

    it "leaves the caller's record as it was" do
      expect(game).to have_attributes(result: "draw", hide_roles: false)
    end
  end
end
