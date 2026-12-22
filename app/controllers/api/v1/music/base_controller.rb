# Base of the music endpoints for MafHost: the token authentication, caching rule and error envelope of the API, with
# the music sync rule (`User#music_sync_access?`) in place of the live protocol one, so either feature can be on alone.
# Contract: docs/superpowers/specs/2026-12-21-music-playlist-sync-design.md
class Api::V1::Music::BaseController < Api::V1::BaseController
  skip_before_action :require_live_protocol_access!
  before_action :require_music_access!

  private

  def require_music_access!
    render_not_found unless current_user.music_sync_access?
  end

  def render_invalid_parameter(parameter)
    render_error(:unprocessable_content, "invalid_parameter", "Invalid #{parameter}", { parameter: })
  end
end
