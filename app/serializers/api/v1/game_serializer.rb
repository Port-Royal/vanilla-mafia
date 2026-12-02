# A game as the API shows it: `summary` for the games list (no roles), `details` with the seats and their roles for
# an authorized token. `writer` (gh-1277) and `host_state` (gh-1280) do not exist yet and are always null.
# Contract: docs/superpowers/specs/2026-12-02-mafhost-api-design.md
class Api::V1::GameSerializer
  def initialize(game, journal_started:)
    @game = game
    @journal_started = journal_started
  end

  def summary
    { slug: game.slug, competition: { slug: game.competition.slug, name: game.competition.name }, played_on: game.played_on,
      table: game.table_key, game_number: game.game_number, games_total: game.games_total, judge: game.judge,
      result: game.result, journal_started:, writer: nil }
  end

  def details
    summary.merge(hide_roles: game.hide_roles, rules_version: GameProtocolEvent::RULES_VERSION, seats:, host_state: nil)
  end

  private

  attr_reader :game, :journal_started

  def seats
    game.seated_participations.map do |participation|
      { seat: participation.seat, player: { slug: participation.player.slug, name: participation.player.name },
        role_code: participation.role_code, status: participation.status }
    end
  end
end
