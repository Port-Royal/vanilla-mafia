# Tells the overlay what a save or delete of a participation, in the admin or with the whole protocol form, did to the
# seats it shows. The admin can also move a participation to another seat or game, so every seat it left or took goes out,
# each as it is stored now.
class BroadcastOverlayParticipationService
  # Each column with the field the overlay knows it by. A seat that changed hands gets all of them.
  FIELDS = { "player_id" => "player_name", "role_code" => "role_code", "status" => "status", "best_move_seats" => "best_move_seats" }.freeze
  PLACE = %w[game_id seat].freeze

  # `changed`: the columns written, for a write the record itself does not know of.
  def self.call(participation:, changed: participation.saved_changes.keys)
    new(participation, changed).call
  end

  def initialize(participation, changed)
    @participation = participation
    @moved = changed.intersect?(PLACE)
    @fields = @moved || participation.destroyed? ? FIELDS.values : FIELDS.slice(*changed).values
  end

  # The games are read in a write transaction: a judge who hides the roles does it either before the check here, and no
  # role goes out, or after the last message, and the overlay then forgets the roles.
  def call
    return if @fields.empty?

    Game.transaction do
      places.each { |game_id, seat| broadcast_seat(Game.lock.find(game_id), seat) if seat }
    end
  end

  private

  def places
    now = [ @participation.game_id, @participation.seat ]
    return [ now ] unless @moved

    [ [ @participation.game_id_before_last_save, @participation.seat_before_last_save ], now ]
  end

  # An empty name clears the whole tile, the role included.
  def broadcast_seat(game, seat)
    participation = game.game_participations.find_by(seat:)
    if participation
      shown_fields(game).each { |field| broadcast_field(game, seat, field, value_of(participation, field)) }
    else
      broadcast_field(game, seat, "player_name", "")
    end
    broadcast_night_block(game, seat) if shown_fields(game).include?("role_code")
  end

  # GameProtocolChannel admits anyone while the game runs, so a role goes out only while roles are public.
  def shown_fields(game)
    game.roles_public? ? @fields : @fields - [ "role_code" ]
  end

  def value_of(participation, field)
    field == "player_name" ? participation.player.name : participation.public_send(field)
  end

  def broadcast_field(game, seat, field, value)
    GameProtocolChannel.broadcast_to(game, { scope: "participation", seat:, field:, value: })
  end

  # Shots and checks carry the team of the seat they name, which comes from its role.
  def broadcast_night_block(game, seat)
    { "shots" => game.public_shots, "checks" => game.public_checks }.each do |scope, entries|
      next if entries.none? { |entry| entry[:target_seat] == seat }

      GameProtocolChannel.broadcast_to(game, { scope:, scope.to_sym => entries })
    end
  end
end
