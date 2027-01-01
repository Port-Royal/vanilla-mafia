# Tells the overlay which fields of its info block the last save of the game changed, as the protocol form does on its
# own autosave. Only the fields the admin can edit are here: the table number and the hide_* settings are not in
# Avo::Resources::Game. The result goes through BroadcastGameStateService.
class BroadcastOverlayGameFieldsService
  # Each column with the field the overlay knows it by and its value there: text, as game_overlay_controller.js trims it.
  FIELDS = {
    "game_number" => [ "game_number", ->(game) { game.game_number.to_s } ],
    "games_total" => [ "games_total", ->(game) { game.games_total.to_s } ],
    "judge" => [ "judge", ->(game) { game.judge.to_s } ],
    "competition_id" => [ "competition", ->(game) { game.competition.name } ]
  }.freeze

  def self.call(game:)
    new(game).call
  end

  def initialize(game)
    @game = game
  end

  # The values are read from the stored game in a write transaction, so a judge's newer save neither goes out before
  # them nor gets overwritten by them on the overlay.
  def call
    changed = FIELDS.slice(*@game.saved_changes.keys).values
    return if changed.empty?

    Game.transaction do
      stored = Game.lock.find(@game.id)
      changed.each do |field, value_of|
        GameProtocolChannel.broadcast_to(stored, { scope: "game", field:, value: value_of.call(stored) })
      end
    end
  end
end
