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
end
