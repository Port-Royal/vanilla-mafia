require "rails_helper"

# The change is saved once the server has drawn the page and before the browser gets it, so before the page can
# subscribe: nothing the cable carries tells the page of it.
RSpec.describe "Overlay change before the first subscription" do
  let_it_be(:game) { create(:game, table_number: 3, played_on: Date.current, judge: "Первый", created_at: 1.hour.ago) }
  let_it_be(:seated) { create(:game_participation, game:, seat: 4, player: create(:player, name: "Четвёртый")) }

  let(:changes) { [ change ] }
  let(:after_drawing) { ->(*) { changes.shift.call if changes.any? } }

  before { ActiveSupport::Notifications.subscribed(after_drawing, "process_action.action_controller") { visit path } }

  context "with the overlay of a game" do
    let(:path) { overlay_game_path(game) }

    context "when the judge changes" do
      let(:change) { -> { Game.find(game.id).update!(judge: "Второй") } }

      it "shows the new judge" do
        expect(page).to have_css("#overlay-judge", text: "Второй", wait: StimulusHelpers::CONNECT_WAIT)
      end
    end

    context "when a player is voted out" do
      let(:change) { -> { GameParticipation.find(seated.id).update!(status: "voted_out") } }

      it "shows the player eliminated" do
        expect(page).to have_css("#seat-4.overlay-tile--eliminated", wait: StimulusHelpers::CONNECT_WAIT)
      end
    end

    # The public may not subscribe to a finished game, so this page's first subscription is refused.
    context "when the game finishes" do
      let(:change) { -> { Game.find(game.id).update!(result: "peace_victory") } }

      it "shows the finished game" do
        expect(page).to have_css("#game-overlay[data-game-overlay-phase-value='finished']", wait: StimulusHelpers::CONNECT_WAIT)
      end
    end
  end

  context "with the overlay of a game when the host's state arrives" do
    let(:path) { overlay_game_path(game) }
    let(:change) { -> { create(:game_host_state, game:, phase: "pause") } }

    it "shows it" do
      expect(page).to have_css("#overlay-host-state", text: /техническая пауза/i, wait: StimulusHelpers::CONNECT_WAIT)
    end

    context "with the host state hidden" do
      let_it_be(:game) { create(:game, hide_host_state: true) }

      # The answer has come once the controller holds the state; only then does the hidden plate mean anything.
      let(:host_phase) do
        'window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")?.hostPhase'
      end

      before { Timeout.timeout(StimulusHelpers::CONNECT_WAIT) { sleep 0.05 until page.evaluate_script(host_phase) == "pause" } }

      it "keeps it hidden" do
        expect(page).to have_no_css("#overlay-host-state")
      end
    end
  end

  context "with the overlay of a table when its next game starts" do
    let(:path) { table_overlay_path(number: 3) }
    let(:change) { -> { create(:game, table_number: 3, played_on: Date.current, judge: "Третий") } }

    it "shows the next game" do
      expect(page).to have_css("#overlay-judge", text: "Третий", wait: StimulusHelpers::CONNECT_WAIT)
    end
  end
end
