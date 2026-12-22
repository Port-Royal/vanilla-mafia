# A track of a followed playlist, named by its key (`youtube:<videoId>`): the stored copy the diff compares each read
# with. Tracks that left the playlist stay as `gone`, so a re-add is recognised.
class MusicTrack < ApplicationRecord
  KEY_FORMAT = /\A[a-z][a-z0-9]{1,15}:[A-Za-z0-9_-]{1,64}\z/
  ISRC_FORMAT = /\A[A-Z]{2}[A-Z0-9]{3}[0-9]{7}\z/

  belongs_to :music_playlist
  has_many :music_changes, dependent: :delete_all
  has_many :music_removals, dependent: :delete_all

  # `present?` would shadow Object#present?, so the predicates and scopes carry the column name.
  enum :state, { present: "present", unavailable: "unavailable", gone: "gone" }, prefix: true, validate: true

  normalizes :isrc, with: ->(isrc) { isrc.delete("-").upcase }

  scope :in_stored_order, -> { order(:first_seen_at, :id) }
  scope :followed_by, ->(user) { joins(music_playlist: :music_source).merge(MusicPlaylist.followed).where(music_sources: { user_id: user.id }) }

  validates :key, format: { with: KEY_FORMAT }, uniqueness: { scope: :music_playlist_id }
  validates :external_id, presence: true, length: { maximum: 64 }
  validates :artist, :title, :first_seen_at, presence: true
  validates :isrc, format: { with: ISRC_FORMAT }, allow_nil: true

  before_save :stamp_state_change, if: :will_save_change_to_state?

  def service
    key.partition(":").first
  end

  # The public page of the track at its service.
  def url
    Music::Connector.classes.fetch(service).track_url(external_id)
  end

  private

  def stamp_state_change
    self.state_changed_at = Time.current
  end
end
