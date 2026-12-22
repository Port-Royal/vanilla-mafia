# A playlist of a music source that is or was followed. Unfollowed rows stay, so following it again resumes its
# tracks instead of announcing them all as new; the database allows one followed playlist per source.
class MusicPlaylist < ApplicationRecord
  belongs_to :music_source
  has_many :music_tracks, dependent: :delete_all
  has_many :music_changes, dependent: :delete_all

  enum :state, { ok: "ok", missing: "missing" }, validate: true

  scope :followed, -> { where(unfollowed_at: nil) }

  validates :external_id, :title, :followed_at, presence: true
  validates :external_id, uniqueness: { scope: :music_source_id }
end
