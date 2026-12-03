# Shared access control for the live protocol: `User#live_protocol_access?`, the same rule as the API.
class Judge::LiveProtocolBaseController < ApplicationController
  before_action :authenticate_user!
  before_action :require_live_protocol_access!
  before_action :set_game

  private

  def require_live_protocol_access!
    head :not_found unless current_user.live_protocol_access?
  end

  def set_game
    @game = Game.find_by!(slug: params[:id])
  end
end
