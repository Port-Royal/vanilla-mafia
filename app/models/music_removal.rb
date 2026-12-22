# A request of the app to take a track out of its playlist, idempotent by the app's client_id. The diff finishes a
# pending one whose key it finds gone; the API and the removal job come with gh-1442.
class MusicRemoval < ApplicationRecord
  belongs_to :user
  belongs_to :api_token, optional: true
  belongs_to :music_track

  enum :status, { pending: "pending", done: "done", failed: "failed" }, validate: true

  validates :client_id, presence: true, length: { maximum: 64 }

  def finish!(outcome)
    update!(status: :done, outcome:, completed_at: Time.current, next_attempt_at: nil)
  end
end
