require "rails_helper"

# The page hears GameProtocolChannel for real, but the specs hand a broadcast payload straight to the overlay
# controller, exactly as the channel would deliver it, to test each payload without the protocol change behind it.
RSpec.describe "Game overlay live nominees" do
  let_it_be(:game) { create(:game) }
  let_it_be(:seated) { create(:game_participation, game:, seat: 4, player: create(:player, name: "Четвёртый")) }

  let(:controller_js) { 'window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")' }

  before do
    visit overlay_game_path(game)
    expect_controller_connected("#game-overlay[data-game-overlay-connected]")
  end

  it "shows the list a broadcast brings" do
    page.execute_script("#{controller_js}.handleUpdate({ scope: 'nominees', seats: [4] })")

    expect(page).to have_css("#overlay-nominees .overlay-night-cell", exact_text: "4")
  end

  it "hides the block when the night clears the list" do
    page.execute_script("#{controller_js}.handleUpdate({ scope: 'nominees', seats: [4] })")
    page.execute_script("#{controller_js}.handleUpdate({ scope: 'nominees', seats: [] })")

    expect(page).to have_no_css("#overlay-nominees")
  end
end
