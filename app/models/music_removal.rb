# A request of the app to take a track out of its playlist, idempotent by the app's client_id. Music::RemoveTrackJob
# carries it out through the connector; the diff finishes a pending one whose key it finds gone. A pending removal
# without next_attempt_at waits for its source to be reconnected.
class MusicRemoval < ApplicationRecord
  belongs_to :user
  belongs_to :api_token, optional: true
  belongs_to :music_track

  enum :status, { pending: "pending", done: "done", failed: "failed" }, validate: true

  scope :due, -> { pending.where(next_attempt_at: ..Time.current) }
  scope :of_source, ->(source) { joins(music_track: :music_playlist).where(music_playlists: { music_source_id: source.id }) }

  validates :client_id, presence: true, length: { maximum: 64 }

  def due?
    pending? && next_attempt_at.present? && next_attempt_at <= Time.current
  end

  def finish!(outcome)
    complete!(:done, outcome)
  end

  def fail!(outcome)
    complete!(:failed, outcome)
  end

  private

  def complete!(status, outcome)
    update!(status:, outcome:, completed_at: Time.current, next_attempt_at: nil)
  end
end
