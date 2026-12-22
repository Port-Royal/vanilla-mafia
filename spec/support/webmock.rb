require "webmock/rspec"

# No spec reaches the internet: every outside call is stubbed. Localhost stays open for Capybara and the browser driver.
WebMock.disable_net_connect!(allow_localhost: true)
