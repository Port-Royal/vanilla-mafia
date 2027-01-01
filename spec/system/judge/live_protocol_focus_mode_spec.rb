require "rails_helper"

RSpec.describe "Live protocol focus mode" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let_it_be(:game) { create(:game) }

  before { sign_in admin }

  context "when on the live protocol" do
    before do
      visit live_judge_protocol_path(game)
      # The controller renders the console in connect().
      expect_controller_connected("#lp-work")
    end

    it "hides the site top bar" do
      expect(page).to have_no_css("#site-top-bar", visible: :all)
    end

    it "hides the site footer" do
      expect(page).to have_no_css("#site-footer", visible: :all)
    end

    context "when copying the overlay link" do
      before do
        expect_controllers_connected
        page.execute_script(<<~JS)
          window.copiedText = null
          Object.defineProperty(navigator, "clipboard", { configurable: true, value: { writeText: (text) => { window.copiedText = text; return Promise.resolve() } } })
        JS
        click_button I18n.t("live_protocols.overlay_link.copy")
      end

      it "confirms the copy on the button" do
        expect(page).to have_button(I18n.t("live_protocols.overlay_link.copied"))
      end

      it "puts the table overlay URL on the clipboard" do
        expect(page).to have_button(I18n.t("live_protocols.overlay_link.copied"))
        expect(URI(page.evaluate_script("window.copiedText")).path).to eq(overlay_path)
      end

      it "keeps the console keys working while the button has focus" do
        press_keys("5")
        expect(page).to have_css(".lp-group > div", exact_text: "5")
      end
    end

    it "keeps a way back to the protocol form and the protocols list" do
      within("#live-protocol-bar") do
        expect(page).to have_link(I18n.t("live_protocols.edit_link"), href: edit_judge_protocol_path(game))
        expect(page).to have_link(I18n.t("live_protocols.list_link"), href: judge_protocols_path)
      end
    end

    context "with the console width measured" do
      let(:console_width) { page.evaluate_script("document.getElementById('live-protocol').getBoundingClientRect().width") }
      let(:window_width) { page.evaluate_script("window.innerWidth") }

      it "spreads the console over the full window width" do
        expect(console_width).to be >= window_width - 48
      end
    end

    it "fits the console in the window height" do
      expect(page.evaluate_script("document.documentElement.scrollHeight <= window.innerHeight")).to be(true)
    end
  end

  context "when on the protocol form" do
    before { visit edit_judge_protocol_path(game) }

    it "shows the site top bar" do
      expect(page).to have_css("#site-top-bar")
    end
  end
end
