require "rails_helper"

RSpec.describe BroadcastGameStateService do
  let(:sent) { [] }
  let(:game) { create(:game, **loaded) }
  # What other requests store between this one's load and its save, and between its save and the call.
  let(:stored_before_save) { {} }
  let(:stored_after_save) { {} }
  let(:store) { ->(changes) { Game.where(id: game.id).update_all(changes) if changes.any? } }
  let(:phase) { ->(name) { [ GameProtocolChannel, game, { scope: "phase", phase: name } ] } }
  let(:journal_signal) { ->(finished, finishes_count) { [ LiveProtocolChannel, game, { scope: "journal", finished:, finishes_count: } ] } }
  let(:role_visibility) do
    lambda do |hide_roles|
      [
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: hide_roles } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ]
    end
  end

  before do
    [ GameProtocolChannel, LiveProtocolChannel ].each do |channel|
      allow(channel).to receive(:broadcast_to) { |target, payload| sent << [ channel, target, payload ] }
    end
    store.call(stored_before_save)
    game.update!(saved)
    store.call(stored_after_save)
    described_class.call(game:)
  end

  context "when the game has finished" do
    let(:loaded) { { hide_roles: true } }
    let(:saved) { { result: "draw" } }

    it "sends the phase, the journal signal, then the roles" do
      expect(sent).to eq([ phase.call("finished"), journal_signal.call(true, 1), *role_visibility.call("0") ])
    end
  end

  context "when only the roles of a running game have been hidden" do
    let(:loaded) { { hide_roles: false } }
    let(:saved) { { hide_roles: true } }

    it "hides the roles and empties the checks" do
      expect(sent).to eq(role_visibility.call("1"))
    end
  end

  context "when neither the result nor hide_roles has changed" do
    let(:loaded) { { hide_roles: true } }
    let(:saved) { { judge: "Другой" } }

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the result of a finished game has been corrected" do
    let(:loaded) { { result: "draw", hide_roles: true } }
    let(:saved) { { result: "mafia_victory" } }

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when another request hides the roles of a game this one sets back in progress" do
    let(:loaded) { { result: "draw", hide_roles: false } }
    let(:saved) { { result: "in_progress" } }
    let(:hidden_running_game) { [ phase.call("start"), journal_signal.call(false, 0), *role_visibility.call("1") ] }

    context "with the other saved first" do
      let(:stored_before_save) { { hide_roles: true } }

      it "sends the phase, the journal signal, then hides the roles" do
        expect(sent).to eq(hidden_running_game)
      end
    end

    context "with the other saved last" do
      let(:stored_after_save) { { hide_roles: true } }

      it "sends the phase, the journal signal, then hides the roles" do
        expect(sent).to eq(hidden_running_game)
      end
    end
  end

  # The other request announces its own change; this one's is already undone and must not go out.
  context "when another request undoes the change before it is announced" do
    let(:loaded) { { hide_roles: true } }

    context "with the roles hidden again" do
      let(:saved) { { hide_roles: false } }
      let(:stored_after_save) { { hide_roles: true } }

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end

    context "with the finished game set back in progress" do
      let(:saved) { { result: "draw" } }
      let(:stored_after_save) { { result: "in_progress" } }

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end
  end

  # The other request has told the overlay that the game runs with its roles hidden.
  context "when another request sets a finished game back in progress before this one saves" do
    let(:loaded) { { result: "draw", hide_roles: true } }
    let(:stored_before_save) { { result: "in_progress" } }

    context "with this one switching hiding off" do
      let(:saved) { { hide_roles: false } }

      it "sends the roles" do
        expect(sent).to eq(role_visibility.call("0"))
      end
    end

    context "with this one correcting the result" do
      let(:saved) { { result: "mafia_victory" } }

      it "sends the phase, the journal signal, then the roles" do
        expect(sent).to eq([ phase.call("finished"), journal_signal.call(true, 1), *role_visibility.call("0") ])
      end
    end
  end
end
