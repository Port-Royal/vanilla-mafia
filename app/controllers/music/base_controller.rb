module Music
  # The music pages under the profile: judges with the `music_sync` toggle on and a claimed player (the profile needs
  # one). Anyone else gets 404, as the API tokens do.
  class BaseController < ApplicationController
    before_action :authenticate_user!
    before_action :require_music_access!

    private

    def require_music_access!
      head :not_found unless current_user.music_sync_access? && current_user.claimed_player?
    end

    def music_panel_path
      edit_profile_path(anchor: "music")
    end

    def youtube_source
      current_user.music_sources.find_by!(service: Connector::Youtube.service)
    end
  end
end
