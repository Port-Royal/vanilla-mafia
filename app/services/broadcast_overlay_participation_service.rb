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

  # No one else can save the game while a seat goes out: a judge who hides the roles does it either before the check, and
  # no role goes out, or after the seat's last message, and the overlay then forgets the roles.
  def call
    return if @fields.empty?

    places.each do |game_id, seat|
      Game.find(game_id).with_stored_state { |stored| BroadcastOverlaySeatService.call(stored:, seat:, fields: @fields) } if seat
    end
  end

  private

  def places
    now = [ @participation.game_id, @participation.seat ]
    return [ now ] unless @moved

    [ [ @participation.game_id_before_last_save, @participation.seat_before_last_save ], now ]
  end
end
