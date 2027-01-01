class Player < ApplicationRecord
  include Sluggable
  slug_source :name

  has_many :game_participations, dependent: :restrict_with_error
  has_many :games, through: :game_participations
  has_many :player_awards, dependent: :destroy
  has_many :awards, through: :player_awards
  has_many :player_claims, dependent: :destroy
  has_many :news_player_mentions, dependent: :destroy
  has_many :breakdown_seats, dependent: :nullify
  has_many :telegram_authors, dependent: :nullify
  has_many :mentioning_news, through: :news_player_mentions, source: :news
  has_one :user
  has_one_attached :photo

  # Unlinks through the user instead of `dependent: :nullify`, which writes the column without callbacks: the user's
  # own unlink callback then revokes their API tokens. The destroy transaction keeps this safe: if the destroy is halted
  # or raises, whatever the callback order, the unlink and the revoke roll back with it. Declaring it after the
  # restricting associations only skips those writes when a restriction stops the destroy.
  before_destroy :unlink_user

  PHOTO_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_PHOTO_SIZE = 5.megabytes

  validates :name, presence: true, uniqueness: true
  validate :validate_photo, if: -> { photo.attached? }

  # Declared after the photo, whose own callback stores the file: an overlay told of the photo asks for it at once. A
  # deleted photo only touches the player, so any update counts: the overlay skips what it already shows.
  after_update_commit -> { BroadcastOverlayPlayerService.call(player: self) }

  def claimed?
    user.present?
  end

  def claimed_by?(check_user)
    user == check_user
  end

  DEFAULT_PHOTO_PATH = "/img/nophoto.jpg".freeze

  scope :ordered, -> { order(position: :asc, name: :asc) }

  # Judges pick the regulars from the top of the suggestion list; players gone for a long time sink to the bottom.
  # The last game date is a correlated subquery rather than a join with GROUP BY, so the scope combines with the
  # grouped stats scopes. Games up to today count, in-progress ones too, since sitting at the table today is the
  # freshest sign of a regular; a game booked for a later day would pin its players to the top before they play, so
  # it waits for its date. MAX skips games with no date, so a player without a past dated game sorts with those who
  # never played. Names are unique, which makes them a stable tie-breaker. The order is built from Arel nodes, not a
  # raw string, so the relation stays reversible for `last` and `reverse_order`.
  scope :by_last_game, -> {
    games = Game.arel_table
    last_played_on = GameParticipation.joins(:game)
      .where(GameParticipation.arel_table[:player_id].eq(arel_table[:id]))
      .where(games[:played_on].lteq(Date.current))
      .select(games[:played_on].maximum)

    order(Arel::Nodes::Grouping.new(last_played_on.arel).desc.nulls_last, :name)
  }

  scope :ranked, -> {
    order(
      Arel.sql("total_rating DESC, wins_count DESC, games_count DESC"),
      name: :asc
    )
  }

  scope :with_stats_for_competition, ->(competition) {
    with_aggregated_stats.where(games: { competition_id: competition.subtree_ids })
  }

  scope :with_aggregated_stats, -> {
    joins(game_participations: :game)
      .group(:id)
      .select(
        "players.*",
        "COUNT(game_participations.id) AS games_count",
        Arel::Nodes::Sum.new([ Arel::Nodes::Case.new.when(GameParticipation::WON).then(1).else(0) ]).as("wins_count"),
        "ROUND(SUM(COALESCE(game_participations.plus, 0) - COALESCE(game_participations.minus, 0) + COALESCE(game_participations.best_move, 0)), 2) AS total_rating"
      )
  }

  private

  # Skips validation, like the nullify it replaces: an invalid user must not block deleting the player.
  def unlink_user
    claimant = user
    return unless claimant

    claimant.player = nil
    claimant.save!(validate: false)
  end

  def validate_photo
    unless photo.content_type.in?(PHOTO_CONTENT_TYPES)
      errors.add(:photo, :content_type)
    end

    if photo.byte_size > MAX_PHOTO_SIZE
      errors.add(:photo, :file_size, count: MAX_PHOTO_SIZE / 1.megabyte)
    end
  end
end
