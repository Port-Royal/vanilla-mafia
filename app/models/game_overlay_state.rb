# What the overlay of a game shows, read once: the page is drawn from it, and its version tells an open page whether it
# was drawn from the same state.
class GameOverlayState
  attr_reader :participations_by_seat, :nominees, :checks, :shots, :fouls, :phase, :host_state

  def initialize(game)
    @game = game
    @participations_by_seat = game.game_participations.includes(player: { photo_attachment: :blob }).index_by(&:seat)
    @nominees = game.current_nominees
    @checks = game.public_checks
    @shots = game.public_shots
    @fouls = game.public_fouls
    @phase = game.overlay_phase
    @host_state = game.game_host_state
  end

  # Changes whenever anything the overlay shows does. Viewers get it, so it holds only what the page itself gives away:
  # a digest with a hidden role in it could be tried against every guess. Something new on the overlay belongs here too.
  def version
    Digest::SHA256.hexdigest([ game_fields, seats, nominees, checks, shots, fouls, phase, host_fields ].to_json)
  end

  private

  def game_fields
    [ @game.table_number, @game.game_number, @game.games_total, @game.competition.name, @game.judge,
      @game.roles_public?, @game.hide_game_info, @game.hide_table_info, @game.hide_host_state ]
  end

  def seats
    participations_by_seat.slice(*GameBreakdown::SEAT_NUMBERS).map do |seat, participation|
      player = participation.player
      [ seat, player.name, (player.photo.blob.id if player.photo.attached?), participation.status, participation.best_move_seats,
        (participation.role_code if @game.roles_public?) ]
    end
  end

  # The time it came in, not its age: the age differs on every read.
  def host_fields
    [ host_state.public_payload, host_state.received_at ] if host_state
  end
end
