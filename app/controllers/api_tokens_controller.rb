# Personal API tokens in the profile: create (the value is handed to the next page once) and revoke.
class ApiTokensController < ApplicationController
  before_action :authenticate_user!
  before_action :require_live_protocol_access!

  def create
    token = current_user.api_tokens.new(api_token_params)

    if token.save
      flash[:api_token] = { "id" => token.id, "value" => token.value }
      redirect_to tokens_panel_path, status: :see_other
    else
      redirect_to tokens_panel_path, status: :see_other, alert: token.errors.full_messages.to_sentence
    end
  end

  def destroy
    current_user.api_tokens.active.find(params[:id]).revoke!
    redirect_to tokens_panel_path, status: :see_other
  end

  private

  def require_live_protocol_access!
    head :not_found unless current_user.live_protocol_access?
  end

  def api_token_params
    params.expect(api_token: [ :name ])
  end

  def tokens_panel_path
    edit_profile_path(anchor: "api-tokens")
  end
end
