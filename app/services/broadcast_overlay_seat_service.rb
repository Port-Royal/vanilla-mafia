# Tells the overlay what a seat of the game holds now. Call it inside Game#with_stored_state, with the game it yields: the
# values are then current until the messages are out.
class BroadcastOverlaySeatService
  FIELDS = %w[player_name role_code status best_move_seats].freeze

  # `emptied`: the save took the player off the seat.
  def self.call(stored:, seat:, fields:, emptied: false)
    new(stored, seat, fields, emptied).call
  end

  def initialize(stored, seat, fields, emptied)
    @stored = stored
    @seat = seat
    @fields = emptied ? FIELDS : fields
    @emptied = emptied
  end

  # An empty name clears the whole tile, the role included. Another judge may have seated a player on the emptied seat
  # since: that player's whole tile follows, so nothing of the one who left stays on it.
  def call
    participation = @stored.game_participations.find_by(seat: @seat)
    broadcast({ field: "player_name", value: "" }) if @emptied || participation.nil?
    shown_fields.each { |field| broadcast(payload_of(participation, field)) } if participation
  end

  private

  # GameProtocolChannel admits anyone while the game runs, so a role goes out only while roles are public.
  def shown_fields
    @stored.roles_public? ? @fields : @fields - [ "role_code" ]
  end

  def payload_of(participation, field)
    field == "player_name" ? OverlayPlayer.payload(participation.player) : { field:, value: participation.public_send(field) }
  end

  def broadcast(payload)
    GameProtocolChannel.broadcast_to(@stored, { scope: "participation", seat: @seat, **payload })
  end
end
