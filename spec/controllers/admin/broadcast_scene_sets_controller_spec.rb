require "rails_helper"

# The routes let only admins reach this controller. Controller specs skip that route constraint, so these check that the
# controller still turns everyone else away by itself.
RSpec.describe Admin::BroadcastSceneSetsController, type: :controller do
  include Devise::Test::ControllerHelpers

  let_it_be(:regular_user) { create(:user) }

  describe "GET #index" do
    context "when not signed in" do
      before { get :index }

      it { expect(response).to redirect_to(new_user_session_path) }
    end

    context "when signed in without the admin role" do
      before do
        sign_in regular_user
        get :index
      end

      it { expect(response).to have_http_status(:not_found) }
    end
  end
end
