# Errors rendered the way production renders them: through the exceptions app, as the site's error pages, instead of
# the debugging page every request gets in tests because they all count as local.
RSpec.shared_context "with production error pages" do
  around do |example|
    env = Rails.application.env_config
    original_show = env["action_dispatch.show_exceptions"]
    original_local = env["action_dispatch.show_detailed_exceptions"]
    env["action_dispatch.show_exceptions"] = :all
    env["action_dispatch.show_detailed_exceptions"] = false
    example.run
  ensure
    env["action_dispatch.show_exceptions"] = original_show
    env["action_dispatch.show_detailed_exceptions"] = original_local
  end
end
