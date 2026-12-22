# The user's playlist changes after a cursor, in cursor order, a page at a time. A cursor above the highest change id
# ever issued (a database restored from an older backup) answers 410 cursor_expired: the client reads the snapshot
# again. `since` is checked before `limit`.
class Api::V1::Music::ChangesController < Api::V1::Music::BaseController
  LIMITS = 1..500
  DEFAULT_LIMIT = 200
  # Decimal digits only: Integer() would also take "1_0" or "0x10".
  DECIMAL = /\A\d+\z/

  def index
    since = cursor
    return render_invalid_parameter("since") unless since

    limit = page_size
    return render_invalid_parameter("limit") unless limit
    return render_error(:gone, "cursor_expired", "The cursor is past the last change") if since > MusicChange.last_issued_id

    changes = current_user.music_changes.where(id: (since + 1)..).order(:id).limit(limit + 1)
                          .includes(:music_track, music_playlist: :music_source).to_a
    page = changes.first(limit)
    render json: { changes: page.map { Api::V1::MusicSerializer.change(it) }, next_cursor: (page.empty? ? since : page.last.id).to_s,
                   has_more: changes.size > limit }
  end

  private

  # Omitted or empty: every change.
  def cursor
    value = params[:since]
    return 0 if value.blank?

    value.to_i if value.is_a?(String) && DECIMAL.match?(value)
  end

  def page_size
    value = params[:limit]
    return DEFAULT_LIMIT if value.blank?

    value.to_i if value.is_a?(String) && DECIMAL.match?(value) && LIMITS.cover?(value.to_i)
  end
end
