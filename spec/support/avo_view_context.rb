# Avo actions reach the app's routes through `main_app`, which Avo::BaseAction delegates to `view_context`, and that
# comes from Avo::Current. Outside a request nothing sets it, so this builds one from the app's controller with a test
# request, enough for the route helpers to build paths. It depends on that delegation: if Avo stops routing `main_app`
# through `view_context`, these specs fail with NoMethodError rather than pass.
RSpec.shared_context "with an Avo view context" do
  before do
    controller = ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create
    Avo::Current.view_context = controller.view_context
  end
end
