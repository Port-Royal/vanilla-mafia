require "rails_helper"

# The judge routes already admit only users who can manage protocols; the controllers check again on their own, so a
# route moved out of that block stays closed. An anonymous controller has its own route, outside the block.
RSpec.describe ProtocolAccess, type: :controller do
  include Devise::Test::ControllerHelpers

  controller(ApplicationController) do
    include ProtocolAccess

    def index
      head :ok
    end
  end

  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:player) { create(:user) }

  context "when signed out" do
    before { get :index }

    it { expect(response).to redirect_to(new_user_session_path) }
  end

  context "when the user cannot manage protocols" do
    before do
      sign_in player
      get :index
    end

    it { expect(response).to have_http_status(:not_found) }
  end

  context "when a judge or an admin asks" do
    let(:statuses) do
      [ judge, admin ].map do |user|
        sign_in user
        get :index
        response.status
      end
    end

    it { expect(statuses).to eq([ 200, 200 ]) }
  end
end
