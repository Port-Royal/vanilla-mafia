# A game as the API shows it: `summary` for the games list (no roles), `details` with the seats and their roles for
# an authorized token. `writer` is who leads the journal, as the requesting token (`viewer`) sees it; `host_state` is
# the last accepted host state, or null.
# Contract: docs/superpowers/specs/2026-12-02-mafhost-api-design.md
class Api::V1::GameSerializer
  def initialize(game, journal_started:, viewer:)
    @game = game
    @journal_started = journal_started
    @viewer = viewer
  end

  def summary
    { slug: game.slug, competition: { slug: game.competition.slug, name: game.competition.name }, played_on: game.played_on,
      table: game.table_key, game_number: game.game_number, games_total: game.games_total, judge: game.judge,
      result: game.result, journal_started:, writer: GameWriterSerializer.new(game.game_writer).for_api(viewer) }
  end

  def details
    summary.merge(hide_roles: game.hide_roles, rules_version: GameProtocolEvent::RULES_VERSION, seats:, host_state:)
  end

  private

  attr_reader :game, :journal_started, :viewer

  def host_state
    state = game.game_host_state
    state.as_api if state
  end

  def seats
    game.seated_participations.map do |participation|
      { seat: participation.seat, player: { slug: participation.player.slug, name: participation.player.name },
        role_code: participation.role_code, status: participation.status }
    end
  end
end
