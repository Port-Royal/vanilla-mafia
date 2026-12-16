require "rails_helper"

# The routes let only admins reach this controller. Controller specs skip that route constraint, so these check that the
# controller still turns everyone else away by itself.
RSpec.describe Admin::BroadcastSettingsController, type: :controller do
  include Devise::Test::ControllerHelpers

  let_it_be(:regular_user) { create(:user) }

  describe "GET #show" do
    context "when not signed in" do
      before { get :show }

      it { expect(response).to redirect_to(new_user_session_path) }
    end

    context "when signed in without the admin role" do
      before do
        sign_in regular_user
        get :show
      end

      it { expect(response).to have_http_status(:not_found) }
    end
  end

  describe "PATCH #update" do
    context "when signed in without the admin role" do
      before do
        sign_in regular_user
        patch :update, params: { broadcast_setting: { city: "Бангкок" } }
      end

      it { expect(response).to have_http_status(:not_found) }
      it { expect(BroadcastSetting.count).to eq(0) }
    end
  end
end
