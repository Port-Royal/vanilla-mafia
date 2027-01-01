require "rails_helper"

# The page hears GameProtocolChannel for real, but the specs hand a broadcast payload straight to the overlay
# controller, exactly as the channel would deliver it, to test each payload without the protocol change behind it.
RSpec.describe "Game overlay live night colours" do
  let_it_be(:roles) { %w[don peace].map { |code| create(:role, code:) } }
  let_it_be(:game) { create(:game) }
  let_it_be(:seated) { create(:game_participation, game:, seat: 3, role_code: "peace", player: create(:player, name: "Третий")) }
  let_it_be(:shot) { create(:game_protocol_event, game:, kind: "shot", phase: "night", day_number: 0, target_seats: [ 3 ]) }

  let(:controller_js) { 'window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")' }

  before do
    visit overlay_game_path(game)
    expect_controller_connected("#game-overlay[data-game-overlay-connected]")
    page.execute_script("arguments[0].forEach((payload) => #{controller_js}.handleUpdate(payload))", payloads)
  end

  context "with the page as rendered" do
    let(:payloads) { [] }

    it "shows the shot in the team's colour" do
      expect(page).to have_css("#overlay-night .overlay-night-cell[data-colour='red']", exact_text: "3")
    end
  end

  context "when the role of the player shot changes" do
    let(:payloads) { [ { scope: "participation", seat: 3, field: "role_code", value: "don" } ] }

    it "recolours the shot" do
      expect(page).to have_css("#overlay-night .overlay-night-cell[data-colour='black']", exact_text: "3")
    end
  end

  context "when roles are hidden" do
    let(:payloads) { [ { scope: "game", field: "hide_roles", value: "1" }, { scope: "checks", checks: [] } ] }

    it "turns the shot neutral" do
      expect(page).to have_css("#overlay-night .overlay-night-cell[data-colour='neutral']", exact_text: "3")
    end
  end
end
