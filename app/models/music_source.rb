# A connected account of a music service (YouTube today): its OAuth tokens and its followed playlist. One per user and
# service. The connector refreshes the access token itself; a refused refresh moves the source to needs_reconnect.
class MusicSource < ApplicationRecord
  belongs_to :user
  has_many :music_playlists, dependent: :delete_all
  has_one :followed_playlist, -> { followed }, class_name: "MusicPlaylist", inverse_of: :music_source

  encrypts :access_token, :refresh_token
  self.filter_attributes += %i[access_token refresh_token]

  enum :state, { active: "active", needs_reconnect: "needs_reconnect" }, validate: true

  validates :service, inclusion: { in: ->(_) { Music::Connector.services } }, uniqueness: { scope: :user_id }
  validates :account_id, :refresh_token, :scopes, presence: true

  before_save :stamp_state_change, if: -> { new_record? || will_save_change_to_state? }

  def connector
    Music::Connector.for(self)
  end

  # The user is told once per transition.
  def mark_needs_reconnect!(code)
    update!(state: :needs_reconnect, last_error: code)
    Music::Notifications.needs_reconnect(self) if saved_change_to_state?
  end

  # Follows the playlist `ref` names (a Music::Connector::PlaylistRef) instead of the one followed now. A playlist
  # followed before is the same row again, so its stored tracks resume.
  def follow!(ref)
    transaction do
      current = music_playlists.followed.first
      if current && current.external_id == ref.external_id
        current.tap { it.update!(title: ref.title) }
      else
        current.update!(unfollowed_at: Time.current) if current
        music_playlists.find_or_initialize_by(external_id: ref.external_id).tap do |playlist|
          # A new follow gets its own day before a failing sync is reported again.
          playlist.update!(title: ref.title, followed_at: Time.current, unfollowed_at: nil, stale_notified_at: nil)
        end
      end
    end
  end

  def unfollow_playlists!
    now = Time.current
    music_playlists.followed.update_all(unfollowed_at: now, updated_at: now)
  end

  private

  def stamp_state_change
    self.state_changed_at = Time.current
  end
end
