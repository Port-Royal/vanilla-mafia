# Stimulus controllers connect only after importmap has loaded their modules, which starts once the page has
# loaded. On a busy machine (a full suite, other suites running alongside) that can outlast Capybara's 2 s default,
# and a spec that acts earlier talks to a page with no controller behind it. Wait for a mark the controller
# itself puts on the page in connect(), with room for a slow boot.
#
#   expect_controller_connected("form[data-autosave-form-connected]")
#
# The same goes for what a page shows, or the database holds, only once the server has answered a request the page
# made on its own (a save from the send queue, an autosave, a take over): nothing on the page tells of the answer
# sooner, so such an assertion passes `wait: StimulusHelpers::SERVER_ANSWER_WAIT`.
module StimulusHelpers
  CONNECT_WAIT = 10
  SERVER_ANSWER_WAIT = 10

  def expect_controller_connected(selector)
    expect(page).to have_css(selector, wait: CONNECT_WAIT)
  end
end

RSpec.configure do |config|
  config.include StimulusHelpers, type: :system
end
