# The JSON error envelope every API answer uses, and the caching ban every API answer carries, errors included.
module Api::ErrorEnvelope
  private

  def forbid_caching
    response.headers["Cache-Control"] = "private, no-store"
  end

  def render_error(status, code, message, details = {})
    render json: { error: { code:, message:, details: } }, status:
  end
end
