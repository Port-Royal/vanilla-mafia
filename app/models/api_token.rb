# A judge's personal token for the JSON API, one per device. Only the SHA-256 digest is stored: the value exists in
# memory right after creation (`value`) and is shown to the user once.
class ApiToken < ApplicationRecord
  PREFIX = "vm_pat_".freeze
  RANDOM_LENGTH = 32
  NAME_MAX_LENGTH = 100
  LAST_USED_PRECISION = 1.minute

  belongs_to :user
  has_many :game_writers, dependent: :delete_all
  has_many :game_host_states, dependent: :delete_all
  has_many :music_removals, dependent: :nullify
  has_one :music_device, dependent: :delete

  attr_reader :value

  validates :name, presence: true, length: { maximum: NAME_MAX_LENGTH }

  scope :active, -> { where(revoked_at: nil) }

  before_create :generate_value

  def self.digest(value)
    Digest::SHA256.hexdigest(value)
  end

  def self.authenticate(value)
    active.find_by(token_digest: digest(value))
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  # Writes at most once a minute, the precision the profile shows, so API calls do not write on every request.
  def touch_last_used!(now = Time.current)
    return if last_used_at && last_used_at > now - LAST_USED_PRECISION

    update_column(:last_used_at, now)
  end

  private

  def generate_value
    @value = "#{PREFIX}#{SecureRandom.base58(RANDOM_LENGTH)}"
    self.token_digest = self.class.digest(@value)
  end
end
