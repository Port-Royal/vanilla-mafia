# Who leads a game's live protocol journal: one API token (a MafHost device) or one browser's session of the web live
# protocol, known by a random id the page keeps per game in localStorage. A game has one record: a released claim
# stays on it with `released_at`, because only the last writer may claim a free game back by simply writing.
# Contract: "One writer per game" in docs/superpowers/specs/2026-12-02-mafhost-api-design.md
class GameWriter < ApplicationRecord
  WEB_ID_MAX_LENGTH = 64

  # The client asking to write: a token as its user, or a browser's web id as the signed-in user.
  Sender = Data.define(:user, :api_token, :web_id) do
    def self.api(token)
      new(user: token.user, api_token: token, web_id: nil)
    end

    def self.web(user, web_id)
      new(user:, api_token: nil, web_id:)
    end
  end

  belongs_to :game
  belongs_to :user
  belongs_to :api_token, optional: true

  validates :claimed_at, presence: true
  validates :web_id, length: { maximum: WEB_ID_MAX_LENGTH }
  validate :one_identity

  def leads?
    released_at.nil?
  end

  def kind
    api_token_id ? "api_token" : "web"
  end

  # A web id is no secret: judges see it on the page and over LiveProtocolChannel. A browser holds the claim only for the
  # user who signed in when it claimed.
  def held_by?(sender)
    sender.api_token ? api_token_id == sender.api_token.id : api_token_id.nil? && web_id == sender.web_id && user_id == sender.user.id
  end

  # The sender leads from `now`.
  def take(sender, now)
    update!(user: sender.user, api_token: sender.api_token, web_id: sender.web_id, claimed_at: now, released_at: nil)
  end

  # Games have no owner and judges know each other by their players' names.
  def user_name
    user.claimed_player? ? user.player.name : user.email
  end

  private

  def one_identity
    errors.add(:base, :identity) if api_token.nil? == web_id.blank?
  end
end
