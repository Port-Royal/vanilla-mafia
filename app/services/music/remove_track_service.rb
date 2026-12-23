module Music
  # Carries out a pending removal through the connector of the track's source. Success marks the track gone and
  # records the gone / removal change in one transaction with the end of the removal, so the app's cursor confirms it.
  # Only a Transient error counts as an attempt; quota and rate limits only move the next attempt, and errors that
  # cannot heal end the removal failed at once. Retries are picked up by RetryRemovalsJob through next_attempt_at.
  class RemoveTrackService
    BACKOFF = [ 1.minute, 5.minutes, 30.minutes, 2.hours, 6.hours ].freeze

    def self.call(removal) = new(removal).call

    def initialize(removal)
      @removal = removal
      @track = removal.music_track
      @playlist = @track.music_playlist
      @source = @playlist.music_source
    end

    def call
      return @removal.update!(next_attempt_at: nil) if @source.needs_reconnect?
      return @removal.finish!("already_gone") if @track.state_gone?

      result = @source.connector.remove(@playlist.external_id, @track)
      MusicRemoval.transaction { record(result) }
    rescue Connector::Revoked => e
      @source.mark_needs_reconnect!(e.code)
      @removal.update!(next_attempt_at: nil)
    rescue Connector::QuotaExceeded => e
      @removal.update!(next_attempt_at: e.retry_at)
    rescue Connector::RateLimited => e
      @removal.update!(next_attempt_at: e.retry_after.seconds.from_now)
    rescue Connector::Transient => e
      retry_later(e)
    rescue Connector::Error => e
      fail_with(e.code)
    end

    private

    def record(result)
      @track.update!(state: :gone, item_ids: [])
      MusicChange.create!(user_id: @removal.user_id, music_playlist: @playlist, music_track: @track, kind: :gone, cause: :removal)
      @removal.finish!(result.outcome)
    end

    # After the last wait of BACKOFF the next failure is final.
    def retry_later(error)
      @removal.attempts += 1
      delay = BACKOFF[@removal.attempts - 1]
      return @removal.update!(next_attempt_at: delay.from_now) if delay

      fail_with(error.code)
    end

    # The track stays in the playlist: the host has to remove it by hand.
    def fail_with(code)
      @removal.fail!(code)
      Notifications.removal_failed(@removal)
    end
  end
end
