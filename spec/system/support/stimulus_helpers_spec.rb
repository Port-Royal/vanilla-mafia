require "rails_helper"

RSpec.describe StimulusHelpers do
  before { visit root_path }

  describe "#expect_controller_connected" do
    before do
      page.execute_script(<<~JS)
        setTimeout(() => document.body.insertAdjacentHTML("beforeend", '<div id="late-mark">connected</div>'), 3000)
      JS
    end

    it "waits past Capybara's default wait for the mark" do
      expect_controller_connected("#late-mark")
    end
  end

  describe "#expect_controllers_connected" do
    let(:late_connected) do
      page.evaluate_script(<<~JS)
        Boolean(window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("late"), "late"))
      JS
    end

    before do
      expect_controllers_connected
      page.execute_script(%q(document.body.insertAdjacentHTML("beforeend", '<div id="late" data-controller="menu late"></div>')))
    end

    context "when a controller is registered late" do
      before do
        page.execute_script(<<~JS)
          import("@hotwired/stimulus").then(({ Controller }) => {
            setTimeout(() => window.Stimulus.register("late", class extends Controller {}), 3000)
          })
        JS
      end

      it "waits past Capybara's default wait for it" do
        expect_controllers_connected
        expect(late_connected).to be(true)
      end
    end

    context "when a controller never connects" do
      before { stub_const("StimulusHelpers::CONNECT_WAIT", 0.5) }

      it "fails naming only the controller that is missing" do
        expect { expect_controllers_connected }.to raise_error(Capybara::ExpectationNotMet, "controllers not connected: late")
      end
    end
  end
end
