require "rails_helper"

# The test cable adapter delivers in process like the async one, so the page hears GameProtocolChannel for real, and
# loads the photo from the address the server sent.
RSpec.describe "Game overlay live photos" do
  let_it_be(:game) { create(:game) }

  let!(:player) { create(:player, name: "Алиса") }
  let!(:participation) { create(:game_participation, game:, player:, seat: 1) }
  let(:new_photo) { { io: Rails.root.join("app/assets/images/roles/don.png").open("rb"), filename: "don.png", content_type: "image/png" } }
  let(:controller_js) do
    'window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")'
  end
  let(:photo_state_js) do
    <<~JS
      (() => {
        const photo = document.querySelector("#seat-1 .overlay-photo img")
        return [photo.alt, photo.complete ? photo.naturalWidth : 0, photo.naturalHeight, document.documentElement.dataset.beforeChange]
      })()
    JS
  end
  let(:eventually) do
    lambda do |script, expected|
      page.document.synchronize(10) do
        value = page.evaluate_script(script)
        raise Capybara::ExpectationNotMet, "got #{value.inspect}" unless value == expected

        value
      end
    end
  end

  before do
    visit overlay_game_path(game)
    expect_controller_connected("#game-overlay[data-game-overlay-connected]")
    eventually.call("#{controller_js}.connectedOnce", true)
    page.execute_script("document.documentElement.dataset.beforeChange = 'kept'")
    player.update!(name: "Алиса Новая", photo: new_photo)
  end

  it "shows the player's new name and photo without a reload" do
    expect(eventually.call(photo_state_js, [ "Алиса Новая", 300, 400, "kept" ])).to be_present
  end
end
