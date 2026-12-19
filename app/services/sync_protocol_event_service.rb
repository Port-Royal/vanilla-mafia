# Writes the explicit outcome of a journal event to the fields the overlay lives on, once,
# at the moment of the judge's action. Replaying the journal never comes through here.
class SyncProtocolEventService
  RevertForbidden = Class.new(StandardError)

  STATUS_BY_REASON = { "killed" => "killed_by_mafia", "voted" => "voted_out", "removed" => "banned" }.freeze

  def self.apply(event)
    new(event).apply
  end

  def self.revert(event)
    new(event).revert
  end

  def initialize(event)
    @event = event
    @game = event.game
  end

  def apply
    case @event.kind
    when "roles" then write_roles(@event.metadata["roles"])
    when "player_left" then leave(STATUS_BY_REASON.fetch(@event.metadata["reason"]), first_killed: true)
    when "player_restored" then write_statuses("alive")
    when "best_move" then write(@event.actor_seat, "best_move_seats", @event.target_seats)
    when "game_finished" then finish_game
    end
  end

  def revert
    case @event.kind
    when "roles" then write_roles(previous_roles)
    when "player_left" then leave("alive", first_killed: false)
    when "player_restored" then write_statuses("banned")
    when "best_move" then write(@event.actor_seat, "best_move_seats", nil)
    when "game_finished" then raise RevertForbidden, "game_finished cannot be reverted"
    end
  end

  private

  # Journals written before previous_roles existed just clear the roles.
  def previous_roles
    @event.metadata["previous_roles"] || @event.metadata["roles"].transform_values { nil }
  end

  def write_roles(role_codes)
    role_codes.each { |seat, role_code| write(seat.to_i, "role_code", role_code) }
  end

  def write_statuses(status)
    @event.target_seats.each { |seat| write(seat, "status", status) }
  end

  def leave(status, first_killed:)
    write_statuses(status)
    mark_first_killed(first_killed) if first_night_kill?
  end

  # The player killed on the first night is the first killed (ПУ) of the game page. Every night
  # comes after the day it is numbered with, so the first one is numbered zero.
  def first_night_kill?
    @event.metadata["reason"] == "killed" && @event.day_number.zero?
  end

  # The overlay does not show the first killed, so there is nothing to broadcast. A game has one first killed, so a mark
  # the form left on another seat before the journal started is taken off; undoing the kill does not bring it back.
  def mark_first_killed(value)
    @game.game_participations.update_all(first_shoot: false) if value
    @event.target_seats.each { |seat| @game.game_participations.find_by!(seat:).update!(first_shoot: value) }
  end

  def write(seat, field, value)
    @game.game_participations.find_by!(seat:).update!(field => value)
    broadcast(scope: "participation", seat:, field:, value:) if field != "role_code" || @game.roles_public?
  end

  def broadcast(payload)
    ActiveRecord.after_all_transactions_commit { GameProtocolChannel.broadcast_to(@game, payload) }
  end

  def finish_game
    @game.update!(result: @event.metadata["result"])
    ActiveRecord.after_all_transactions_commit { BroadcastOverlayRolesService.call(game: @game) }
  end
end
