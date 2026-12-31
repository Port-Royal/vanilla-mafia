# Who the token belongs to: lets a client check its token and show the account and device it is connected as.
class Api::V1::MeController < Api::V1::BaseController
  def show
    render json: { user: { id: current_user.id, name: user_name }, token: { name: current_api_token.name } }
  end

  private

  def user_name
    current_user.claimed_player? ? current_user.player.name : current_user.email
  end
end
