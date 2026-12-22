module MusicHelper
  # Errors that only mean "try again later".
  MUSIC_TRANSIENT_ERRORS = %w[transient rate_limited incomplete_read network_error invalid_response].freeze

  # "сегодня в 14:20", "вчера в 23:40", else the date and time, in the user's format and time zone.
  def music_moment(value)
    day = format_date(value)
    return t("music.panel.today_at", time: format_time(value)) if day == format_date(Time.current)
    return t("music.panel.yesterday_at", time: format_time(value)) if day == format_date(1.day.ago)

    format_datetime(value)
  end

  def music_playlist_option(playlist)
    t("music.panel.playlist_option", title: playlist.title, tracks: t("music.panel.tracks", count: playlist.item_count))
  end

  def music_read_error(playlist)
    code = playlist.last_read_error
    if code == "playlist_not_found"
      t("music.panel.read_errors.playlist_not_found")
    elsif code == "quota_exceeded"
      reset = Music::Connector::Youtube.quota_reset_after(playlist.last_read_failed_at)
      t("music.panel.read_errors.quota_exceeded", time: format_time(reset))
    elsif MUSIC_TRANSIENT_ERRORS.include?(code)
      t("music.panel.read_errors.transient")
    else
      t("music.panel.read_errors.other", code:)
    end
  end
end
