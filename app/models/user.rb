class User < ApplicationRecord
  LIVE_PROTOCOL_FEATURE = "live_protocol".freeze
  MUSIC_SYNC_FEATURE = "music_sync".freeze
  RANDOM_PASSWORD_SYMBOLS = "!@#$%^&*-_".freeze

  devise :database_authenticatable, :registerable, :recoverable, :rememberable, :validatable,
         :lockable, :timeoutable, :omniauthable, omniauth_providers: [ :google_oauth2 ]

  belongs_to :player, optional: true
  # Every table with a foreign key to users needs an association here with a `dependent:` strategy, or destroying the
  # user (account cancellation, Avo) fails on the constraint. Rows that belong to the user alone go with them; content
  # and other people's records stay, with the link to the user cleared.
  has_many :player_claims, dependent: :destroy
  has_many :reviewed_player_claims, class_name: "PlayerClaim", foreign_key: :reviewed_by_id, inverse_of: :reviewed_by,
                                    dependent: :nullify
  has_many :disputed_player_claims, class_name: "PlayerClaim", foreign_key: :disputed_user_id, inverse_of: :disputed_user,
                                    dependent: :nullify
  has_many :news, foreign_key: :author_id, inverse_of: :author, dependent: :nullify
  has_many :game_breakdowns, foreign_key: :author_id, inverse_of: :author, dependent: :nullify
  has_many :playback_positions, dependent: :delete_all
  # The Telegram allow-list entry goes with the user: a cancelled account must stop the import, and keeping the entry
  # would only make a new stub user on the next message. An admin can add the person back.
  has_many :telegram_authors, dependent: :destroy
  has_many :user_grants, dependent: :destroy
  has_many :grants, through: :user_grants
  has_many :announcement_dismissals, dependent: :destroy
  has_one :podcast_feed_token, dependent: :destroy
  has_many :api_tokens, dependent: :destroy
  has_many :music_sources, dependent: :destroy
  has_many :music_changes, dependent: :delete_all
  has_many :music_removals, dependent: :delete_all
  has_many :game_writers, dependent: :delete_all

  enum :datetime_format, {
    european_24h: "european_24h",
    iso: "iso",
    us_12h: "us_12h"
  }, default: "european_24h"

  validates :locale, inclusion: { in: I18n.available_locales.map(&:to_s) }
  validates :password, password_strength: true, if: :password_required?
  validates :player_id, uniqueness: true, allow_nil: true

  # API tokens are managed on /profile/edit, which needs a claimed player: losing the player revokes them, so no
  # working token is left that its owner cannot see or revoke.
  after_update :revoke_api_tokens, if: -> { saved_change_to_player_id? && player_id.nil? }

  scope :telegram_stubs, -> { where(stub_source: "telegram") }

  # A password nobody types, for accounts created through OAuth. Devise.friendly_token draws from [A-Za-z0-9_-], so
  # about one token in 400 has no digit and no symbol and fails the password strength rule; one character of each
  # class appended to the token makes every result pass.
  def self.random_password
    classes = [ ("a".."z").to_a, ("A".."Z").to_a, ("0".."9").to_a, RANDOM_PASSWORD_SYMBOLS.chars ]
    Devise.friendly_token(32) + classes.map { |chars| chars.sample(random: SecureRandom) }.join
  end

  def self.find_or_create_telegram_stub!(player)
    telegram_stubs.find_by(player_id: player.id) || create_telegram_stub!(player)
  rescue ActiveRecord::RecordNotUnique
    telegram_stubs.find_by!(player_id: player.id)
  end

  def self.create_telegram_stub!(player)
    user = new(
      player: player,
      stub_source: "telegram",
      email: "telegram-#{player.id}@stub.invalid",
      password: SecureRandom.hex(32)
    )
    user.lock_access!(send_instructions: false)
    user
  end
  private_class_method :create_telegram_stub!

  def telegram_stub?
    stub_source == "telegram"
  end

  def active_for_authentication?
    super && !telegram_stub?
  end

  def display_name
    return email unless claimed_player?

    "#{email} (#{player.name})"
  end

  def has_grant?(code)
    grants.exists?(code: code)
  end

  def admin?
    has_grant?("admin")
  end

  def judge?
    has_grant?("judge")
  end

  def editor?
    has_grant?("editor")
  end

  def subscriber?
    has_grant?("subscriber")
  end

  # Episodes pages and the private feed: subscriber or admin grant.
  def podcast_access?
    subscriber? || admin?
  end

  def can_manage_protocols?
    admin? || judge?
  end

  # The live protocol and its API: judge or admin grant, behind the `live_protocol` feature toggle.
  def live_protocol_access?
    can_manage_protocols? && FeatureToggle.enabled?(LIVE_PROTOCOL_FEATURE)
  end

  # Music playlist sync for MafHost: judge or admin grant, behind the `music_sync` feature toggle.
  def music_sync_access?
    can_manage_protocols? && FeatureToggle.enabled?(MUSIC_SYNC_FEATURE)
  end

  # A token is one token: it reaches each API only while the user has that API's access.
  def api_token_access?
    live_protocol_access? || music_sync_access?
  end

  def can_manage_news?
    admin? || editor?
  end

  def can_view_help?
    admin? || judge?
  end

  def claimed_player?
    player_id.present?
  end

  def pending_claim?
    player_claims.pending.exists?
  end

  def pending_claim_for(player)
    player_claims.pending.find_by(player:)
  end

  def pending_dispute?
    player_claims.disputes.pending.exists?
  end

  private

  def revoke_api_tokens
    now = Time.current
    api_tokens.active.update_all(revoked_at: now, updated_at: now)
  end
end
