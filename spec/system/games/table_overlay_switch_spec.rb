require "rails_helper"

# The test cable adapter delivers in process like the async one, so the page hears TableOverlayChannel for real:
# a game created at the table is announced by the game itself. An announcement made before the page has
# subscribed is lost, hence the wait for data-subscribed.
RSpec.describe "Table overlay switching games" do
  let_it_be(:first) { create(:game, table_number: 2, played_on: Date.current, judge: "Первый", created_at: 1.hour.ago) }

  let(:controller_js) do
    'window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("table-overlay"), "table-overlay")'
  end

  before do
    visit table_overlay_path(number: 2)
    expect_controller_connected("#table-overlay[data-subscribed]")
    expect(page).to have_css("#overlay-judge", text: "Первый")
  end

  context "when the next game at the table starts" do
    # The reload is a page load like the first visit: a mark on the old page tells the new one apart, and the new
    # page counts as loaded once its controller has subscribed again.
    before do
      page.execute_script("document.documentElement.dataset.beforeReload = 'true'")
      create(:game, table_number: 2, played_on: Date.current, judge: "Второй")
      expect_controller_connected("html:not([data-before-reload]) #table-overlay[data-subscribed]")
    end

    it "reloads onto the new game" do
      expect(page).to have_css("#overlay-judge", text: "Второй")
    end
  end

  context "when the current game is announced again" do
    before do
      page.execute_script("document.getElementById('overlay-judge').dataset.marker = 'kept'")
      page.execute_script("#{controller_js}.received(arguments[0])", { game_id: first.id })
    end

    it "keeps the page" do
      expect(page).to have_css("#overlay-judge[data-marker='kept']", text: "Первый")
    end
  end
end
