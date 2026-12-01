# The nominations of a leaf competition, one winner per title, after the league rules
# (https://cases.mafleague.asia/tournaments/nominations/). A title goes to the most extra points (Σ+ = допы + ЛХ −
# штрафы): the game score minus the win point, so wins never count. MVP counts every card, a role title only the games
# on that card; a player who never had the card takes no part.
#
# Ties: MVP goes to the higher total in the table, then more don and sheriff games. A role title goes to more points in
# the role (wins included), then more games in the role, then the higher total in the table. Only games with a winner
# count: a game in progress has none yet, and a card without a known role can't tell a win. Whatever still ties goes
# to the player with the lowest id, so the page never flips between reloads.
class CompetitionNominations
  Nomination = Data.define(:title, :role_code, :player, :points)

  ROLE_TITLES = { "red" => "peace", "black" => "mafia", "sheriff" => "sheriff", "don" => "don" }.freeze
  HARD_ROLES = %w[don sheriff].freeze
  WINNING_TEAMS = { "peace_victory" => "red", "mafia_victory" => "black" }.freeze
  WIN_POINT = 1

  def self.call(games:, participations_by_player:)
    new(games:, participations_by_player:).call
  end

  def initialize(games:, participations_by_player:)
    @results = games.reject(&:in_progress?).to_h { |game| [ game.id, game.result ] }
    @participations_by_player = participations_by_player
  end

  def call
    [ mvp, *ROLE_TITLES.map { |title, role_code| role_title(title, role_code) } ].compact
  end

  private

  def mvp
    nomination("mvp", nil) do |player, cards|
      [ extra_points(cards), table_total(player), cards.count { |card| HARD_ROLES.include?(card.role_code) } ]
    end
  end

  def role_title(title, role_code)
    nomination(title, role_code) do |player, cards|
      in_role = cards.select { |card| card.role_code == role_code }
      [ extra_points(in_role), in_role.sum(&:total), in_role.size, table_total(player) ] if in_role.any?
    end
  end

  # The block ranks a player by their cards, best key first; nil leaves the player out.
  def nomination(title, role_code)
    ranked = cards_by_player.filter_map do |player, cards|
      key = yield(player, cards)
      [ player, key ] if key
    end
    return if ranked.empty?

    player, key = ranked.min_by { |candidate, candidate_key| [ *candidate_key.map(&:-@), candidate.id ] }
    Nomination.new(title:, role_code:, player:, points: key.first)
  end

  def cards_by_player
    @cards_by_player ||= @participations_by_player.transform_values { |participations| participations.select { |participation| card?(participation) } }
                                                  .reject { |_player, cards| cards.empty? }
  end

  def card?(participation)
    @results.key?(participation.game_id) && Game::TEAMS.key?(participation.role_code)
  end

  def extra_points(cards)
    cards.sum { |card| card.total - (won?(card) ? WIN_POINT : 0) }
  end

  def won?(card)
    WINNING_TEAMS[@results.fetch(card.game_id)] == Game::TEAMS.fetch(card.role_code)
  end

  def table_total(player)
    @participations_by_player.fetch(player).sum(&:total)
  end
end
