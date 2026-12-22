module Music
  # Follows a playlist of the connected YouTube account. The id must be one of the account's own playlists as YouTube
  # lists them now; the title comes from that list too.
  class YoutubePlaylistsController < BaseController
    def update
      external_id = params.expect(:external_id)
      source = youtube_source
      ref = source.connector.list_playlists.find { |playlist| playlist.external_id == external_id }
      return redirect_to(music_panel_path, alert: t("music.flash.playlist_not_found"), status: :see_other) unless ref

      source.follow!(ref)
      redirect_to music_panel_path, notice: t("music.flash.followed", title: ref.title), status: :see_other
    rescue Connector::Revoked => e
      source.mark_needs_reconnect!(e.code)
      redirect_to music_panel_path, alert: t("music.flash.revoked"), status: :see_other
    rescue Connector::Error
      redirect_to music_panel_path, alert: t("music.flash.service_unavailable"), status: :see_other
    end
  end
end
