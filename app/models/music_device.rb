# One MafHost install, which is one API token: the keys its library holds, reported as a whole by PUT inventory, and
# its FCM token for pushes. A revoked API token keeps its row, but only devices of active tokens are reminded or pushed.
class MusicDevice < ApplicationRecord
  belongs_to :api_token
  has_many :music_library_entries, dependent: :delete_all

  scope :active, -> { joins(:api_token).merge(ApiToken.active) }
  scope :pushable, -> { active.where.not(fcm_token: nil) }
  scope :of_user, ->(user) { joins(:api_token).where(api_tokens: { user_id: user.id }) }

  # FCM refused the token, or the app signed out: no more pushes until it registers again.
  def drop_push!
    update!(fcm_token: nil, fcm_token_registered_at: nil)
  end
end
