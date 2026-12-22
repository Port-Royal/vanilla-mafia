# Personal API tokens in the profile: create (the value is handed to the next page once) and revoke.
# Creating needs access to an API (live protocol or music sync) and a claimed player (the panel lives on
# /profile/edit). Revoking needs only a signed-in owner: a user who lost the grant, or anyone while both toggles are
# off, can still revoke, so a token does not come back to life when access returns.
class ApiTokensController < ApplicationController
  before_action :authenticate_user!
  before_action :require_token_creation_access!, only: :create

  def create
    token = current_user.api_tokens.new(api_token_params)

    if token.save
      flash[:api_token] = { "id" => token.id, "value" => token.value }
      redirect_to tokens_panel_path, status: :see_other
    else
      redirect_to edit_profile_path, status: :see_other, alert: token.errors.full_messages.to_sentence
    end
  end

  def destroy
    current_user.api_tokens.active.find(params[:id]).revoke!
    redirect_to tokens_panel_path, status: :see_other
  end

  private

  def require_token_creation_access!
    head :not_found unless current_user.api_token_access? && current_user.claimed_player?
  end

  def api_token_params
    params.expect(api_token: [ :name ])
  end

  def tokens_panel_path
    edit_profile_path(anchor: "api-tokens")
  end
end
