class PodcastFeedToken < ApplicationRecord
  belongs_to :user

  has_secure_token

  validates :user_id, uniqueness: true

  scope :active, -> { where(revoked_at: nil) }

  def revoke!
    update!(revoked_at: Time.current)
  end

  # Revoking keeps the row because user_id is unique, so a restored subscriber
  # gets this same row back with a new secret: the old URL stays dead.
  def reissue!
    update!(token: self.class.generate_unique_secure_token, revoked_at: nil)
  end

  def revoked?
    revoked_at.present?
  end
end
