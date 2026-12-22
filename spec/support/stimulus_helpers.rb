# Stimulus controllers connect only after importmap has loaded their modules, which starts once the page has
# loaded. On a busy machine (a full suite, other suites running alongside) that can outlast Capybara's 2 s default,
# and a spec that acts earlier talks to a page with no controller behind it. Wait for a mark the controller
# itself puts on the page in connect(), with room for a slow boot.
#
#   expect_controller_connected("form[data-autosave-form-connected]")
module StimulusHelpers
  CONNECT_WAIT = 10

  def expect_controller_connected(selector)
    expect(page).to have_css(selector, wait: CONNECT_WAIT)
  end
end

RSpec.configure do |config|
  config.include StimulusHelpers, type: :system
end
