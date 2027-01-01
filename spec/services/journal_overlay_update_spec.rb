require "rails_helper"

# What goes out when another request changes the game after the commit is in protocol_journal_service_spec.
RSpec.describe JournalOverlayUpdate do
  let_it_be(:role_don) { create(:role, code: "don") }

  let(:hide_roles) { false }
  let(:game) { create(:game, hide_roles:) }
  let!(:participation) { create(:game_participation, game:, seat: 2, role_code: "don", status: "banned") }
  let(:update) { described_class.new(game) }
  let(:sent) { [] }
  let(:role_message) { [ game, { scope: "participation", seat: 2, field: "role_code", value: "don" } ] }
  let(:status_message) { [ game, { scope: "participation", seat: 2, field: "status", value: "banned" } ] }
  let(:phase_message) { [ game, { scope: "phase", phase: "start" } ] }

  before do
    allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] }
  end

  describe ".lists" do
    it "has the payload of every list the overlay shows" do
      expect(described_class.lists(game)).to eq(
        "nominees" => { seats: [] }, "shots" => { shots: [] }, "checks" => { checks: [] }, "fouls" => { fouls: {} }, "phase" => { phase: "start" }
      )
    end
  end

  describe "#send_after_commit" do
    before do
      update.list_changed("phase")
      update.participation_changed(2, "role_code")
      update.participation_changed(2, "status")
    end

    it "sends the stored values in the order they were noted" do
      update.send_after_commit

      expect(sent).to eq([ phase_message, role_message, status_message ])
    end

    it "waits for the commit" do
      Game.transaction do
        update.send_after_commit
        sent << :committing
      end

      expect(sent.first).to eq(:committing)
    end

    it "sends nothing after a rollback" do
      Game.transaction do
        update.send_after_commit
        raise ActiveRecord::Rollback
      end

      expect(sent).to be_empty
    end

    context "when roles are hidden" do
      let(:hide_roles) { true }

      it "leaves the role out" do
        update.send_after_commit

        expect(sent).to eq([ phase_message, status_message ])
      end
    end
  end

  describe "#writer_changed" do
    let!(:writer) { create(:game_writer, :api, game:) }
    let(:message) { { scope: "writer", writer: GameWriterSerializer.new(writer.reload).for_judges } }

    before do
      allow(LiveProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] }
      update.writer_changed
      GameWriter.where(id: writer.id).update_all(released_at: Time.current)
      update.send_after_commit
    end

    it "tells the judges' pages who leads the stored game" do
      expect(sent).to eq([ [ game, message ] ])
    end
  end

  describe "#journal_changed" do
    before do
      allow(LiveProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] }
      update.journal_changed
      Game.where(id: game.id).update_all(result: "draw", finishes_count: 1)
      update.send_after_commit
    end

    it "tells the judges' pages whether the stored game is finished, and which finish it is" do
      expect(sent).to eq([ [ game, { scope: "journal", finished: true, finishes_count: 1 } ] ])
    end
  end

  describe "#roles_revealed" do
    before do
      update.roles_revealed
      update.send_after_commit
    end

    it "sends every role while roles are public" do
      expect(sent).to eq([ [ game, { scope: "game", field: "hide_roles", value: "0" } ], role_message, [ game, { scope: "checks", checks: [] } ] ])
    end

    context "when roles are hidden" do
      let(:hide_roles) { true }

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end
  end
end
