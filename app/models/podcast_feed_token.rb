class PodcastFeedToken < ApplicationRecord
  belongs_to :user

  has_secure_token

  validates :user_id, uniqueness: true

  scope :active, -> { where(revoked_at: nil) }

  # Two first visits (two tabs, a Turbo prefetch) can both miss the lookup;
  # the loser of the insert reads the row the winner created.
  def self.find_or_create_for!(user)
    find_by(user: user) || create!(user: user)
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    find_by!(user: user)
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  # Revoking keeps the row because user_id is unique, so a restored subscriber
  # gets this same row back with a new secret: the old URL stays dead.
  # The lock reloads the row, so a caller holding a stale revoked copy does not
  # rotate a token another request has just reissued and shown.
  def reissue!
    with_lock do
      update!(token: self.class.generate_unique_secure_token, revoked_at: nil) if revoked?
    end
  end

  def revoked?
    revoked_at.present?
  end
end
