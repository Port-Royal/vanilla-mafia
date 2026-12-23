module Music
  # Reads a followed playlist through its connector and brings the stored tracks in line with it, recording each track
  # that appeared or left as a MusicChange. A failed read records nothing: a transient error must never look like a
  # mass deletion. Returns the changes recorded, in cursor order.
  class PlaylistDiffService
    # Reads failing this long since the last sync (or the follow) are worth telling the user about, once.
    STALE_AFTER = 24.hours

    def self.call(playlist) = new(playlist).call

    def initialize(playlist)
      @playlist = playlist
      @source = playlist.music_source
    end

    def call
      snapshot = @source.connector.read_playlist(@playlist.external_id, known_durations:)
      MusicPlaylist.transaction { still_followed? ? apply(snapshot) : [] }
    rescue Connector::Error => e
      record_failure(e)
      []
    end

    private

    # The read takes a while: the judge may unfollow, switch or disconnect meanwhile, and an unfollowed playlist records
    # nothing. Checked inside the (immediate, so write-locked) transaction.
    def still_followed?
      MusicPlaylist.followed.joins(:music_source).merge(MusicSource.active).exists?(@playlist.id)
    end

    def known_durations
      @playlist.music_tracks.where.not(duration_ms: nil).pluck(:external_id).to_set
    end

    def apply(snapshot)
      @now = Time.current
      tracks = @playlist.music_tracks.in_stored_order.index_by(&:key)
      arriving, staying = snapshot.items.partition { |item| tracks[item.key].nil? || tracks[item.key].state_gone? }
      staying.each { |item| refresh(tracks[item.key], item) }
      added = arriving.filter_map { |item| add(tracks[item.key], item) }
      read_keys = snapshot.items.to_set(&:key)
      gone = tracks.values.reject { |track| track.state_gone? || read_keys.include?(track.key) }.map { mark_gone(it) }
      @playlist.update!(title: snapshot.title, last_synced_at: @now, state: :ok, last_read_failed_at: nil,
                        last_read_error: nil, stale_notified_at: nil)
      added.map { record(it, :added, :playlist) } + gone.map { |track, cause| record(track, :gone, cause) }
    end

    # A track still in the playlist: no change, whether it is playable or not.
    def refresh(track, item)
      if item.playable
        track.update!(state: :present, **metadata(item))
      else
        # A video that went private keeps its known artist and title (YouTube calls it "Private video").
        track.update!(state: :unavailable, item_ids: item.item_ids)
      end
    end

    # A new or re-added track => the track. A new item that cannot be played gets no row (nothing to download); a gone
    # one stays gone.
    def add(track, item)
      return unless item.playable

      track ||= MusicTrack.new(music_playlist: @playlist, key: item.key, external_id: item.external_id, first_seen_at: @now)
      track.update!(state: :present, **metadata(item))
      track
    end

    # A read without a duration or ISRC keeps the stored one.
    def metadata(item)
      { item_ids: item.item_ids, artist: item.artist, title: item.title }.merge({ duration_ms: item.duration_ms, isrc: item.isrc }.compact)
    end

    # => [track, cause]. A pending removal of the track means the removal took it out (its job may have died before
    # recording that), so the host is not asked about their own removal.
    def mark_gone(track)
      track.update!(state: :gone, item_ids: [])
      finished = track.music_removals.pending.each { it.finish!("removed") }
      [ track, finished.empty? ? :playlist : :removal ]
    end

    def record(track, kind, cause)
      MusicChange.create!(user_id: @source.user_id, music_playlist: @playlist, music_track: track, kind:, cause:)
    end

    def record_failure(error)
      @playlist.update!(last_read_failed_at: Time.current, last_read_error: error.code)
      case error
      when Connector::Revoked then return @source.mark_needs_reconnect!(error.code)
      when Connector::PlaylistNotFound then @playlist.missing!
      end
      notify_stale
    end

    # A Revoked source has its own notice. A playlist followed again lately counts from the follow, not from a sync of
    # before it was unfollowed.
    def notify_stale
      return if @playlist.stale_notified_at
      return if [ @playlist.last_synced_at, @playlist.followed_at ].compact.max > STALE_AFTER.ago

      @playlist.update!(stale_notified_at: Time.current)
      Notifications.sync_failing(@playlist)
    end
  end
end
