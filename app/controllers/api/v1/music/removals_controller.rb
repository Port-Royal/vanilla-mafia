# The app's requests to remove a track from the playlist, one per request, idempotent by client_id: 202 for a new one,
# 200 with the stored removal for a client_id the user already sent.
class Api::V1::Music::RemovalsController < Api::V1::Music::BaseController
  rescue_from(::Music::RequestRemovalService::Invalid) do |error|
    render_error(:unprocessable_content, "removal_invalid", error.message, { errors: error.errors })
  end
  rescue_from(::Music::RequestRemovalService::UnknownTrack) do |error|
    render_error(:unprocessable_content, "unknown_track", error.message, { key: error.key })
  end
  rescue_from(::Music::RequestRemovalService::NotSupported) do |error|
    render_error(:conflict, "removal_not_supported", error.message, { service: error.service })
  end

  def create
    result = ::Music::RequestRemovalService.call(user: current_user, api_token: current_api_token, client_id: params[:client_id],
                                                 key: params[:key], requested_at: params[:requested_at])
    render json: removal_json(result.removal), status: result.created ? :accepted : :ok
  end

  def show
    removal = current_user.music_removals.find_by(client_id: params[:client_id])
    return render_not_found unless removal

    render json: removal_json(removal)
  end

  private

  def removal_json(removal)
    { removal: Api::V1::MusicSerializer.removal(removal) }
  end
end
