# Base of the JSON API for external live protocol clients (MafHost). A request authenticates with
# `Authorization: Bearer <personal API token>` only: no session, no cookies, no CSRF. The token's user then needs the
# live protocol rule (`User#live_protocol_access?`), as the web live protocol does.
# Contract: docs/superpowers/specs/2026-12-02-mafhost-api-design.md
class Api::V1::BaseController < ActionController::API
  BEARER = /\ABearer (\S+)\z/

  before_action :forbid_caching
  before_action :authenticate_token!
  before_action :require_live_protocol_access!

  # Any write a writer may not make (one writer per game) answers who leads instead.
  rescue_from(GameWriterService::Conflict) do |error|
    render_error(:conflict, "writer_conflict", error.message, { writer: GameWriterSerializer.new(error.writer).for_api(writer_sender) })
  end

  private

  attr_reader :current_api_token

  def current_user
    current_api_token.user
  end

  # An API writer is its token: one device.
  def writer_sender
    GameWriter::Sender.api(current_api_token)
  end

  def forbid_caching
    response.headers["Cache-Control"] = "private, no-store"
  end

  def authenticate_token!
    value = request.authorization.to_s[BEARER, 1]
    @current_api_token = ApiToken.authenticate(value) if value
    return render_unauthenticated unless current_api_token

    current_api_token.touch_last_used!
  end

  def require_live_protocol_access!
    render_not_found unless current_user.live_protocol_access?
  end

  # A missing game answers like missing access, so a client cannot tell them apart.
  def set_game
    @game = Game.find_by(slug: params[:slug])
    render_not_found unless @game
  end

  def render_not_found
    render_error(:not_found, "not_found", "Not found")
  end

  def render_unauthenticated
    response.headers["WWW-Authenticate"] = "Bearer"
    render_error(:unauthorized, "unauthenticated", "Missing or invalid API token")
  end

  def render_error(status, code, message, details = {})
    render json: { error: { code:, message:, details: } }, status:
  end
end
