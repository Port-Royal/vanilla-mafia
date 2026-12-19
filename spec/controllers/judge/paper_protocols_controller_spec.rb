require "rails_helper"

# Through the router the judge routes already turn these users away; dispatched straight to the controller, its own
# check (ProtocolAccess) is what closes the page.
RSpec.describe Judge::PaperProtocolsController, type: :controller do
  include Devise::Test::ControllerHelpers

  let_it_be(:game) do
    create(:game, result: "peace_victory").tap do |finished|
      create(:game_protocol_event, game: finished, kind: "game_finished", metadata: { "result" => "peace_victory" })
    end
  end

  context "when signed out" do
    before { get :show, params: { id: game.slug } }

    it { expect(response).to redirect_to(new_user_session_path) }
  end

  context "when the user cannot manage protocols" do
    before do
      sign_in create(:user)
      get :show, params: { id: game.slug }
    end

    it { expect(response).to have_http_status(:not_found) }
  end
end
