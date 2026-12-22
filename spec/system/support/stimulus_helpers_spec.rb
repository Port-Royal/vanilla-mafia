require "rails_helper"

RSpec.describe StimulusHelpers do
  before do
    visit root_path
    page.execute_script(<<~JS)
      setTimeout(() => document.body.insertAdjacentHTML("beforeend", '<div id="late-mark">connected</div>'), 3000)
    JS
  end

  it "waits past Capybara's default wait for the mark" do
    expect_controller_connected("#late-mark")
  end
end
