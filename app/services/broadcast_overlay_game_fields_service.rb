# Tells the overlay which fields of its info block and which display settings a save of the game wrote, by the protocol
# form, autosaved or saved whole, or in the admin. The result and hide_roles go through BroadcastGameStateService.
class BroadcastOverlayGameFieldsService
  # Each column with the field the overlay knows it by and its value there: text, which
  # game_overlay_controller.js trims, and "1" or "0" for a setting.
  FIELDS = {
    "game_number" => [ "game_number", ->(game) { game.game_number.to_s } ],
    "games_total" => [ "games_total", ->(game) { game.games_total.to_s } ],
    "table_number" => [ "table_number", ->(game) { game.table_number.to_s } ],
    "judge" => [ "judge", ->(game) { game.judge.to_s } ],
    "competition_id" => [ "competition", ->(game) { game.competition.name } ],
    "hide_game_info" => [ "hide_game_info", ->(game) { game.hide_game_info? ? "1" : "0" } ],
    "hide_table_info" => [ "hide_table_info", ->(game) { game.hide_table_info? ? "1" : "0" } ],
    "hide_host_state" => [ "hide_host_state", ->(game) { game.hide_host_state? ? "1" : "0" } ]
  }.freeze

  # `changed`: the columns written. By default, those the last save of this record changed.
  def self.call(game:, changed: game.saved_changes.keys)
    new(game, changed).call
  end

  def initialize(game, changed)
    @game = game
    @fields = FIELDS.slice(*changed).values
  end

  # The values are read from the stored game while no one else can save it, so a newer save neither goes out before them
  # nor gets overwritten by them on the overlay.
  def call
    return if @fields.empty?

    @game.with_stored_state do |stored|
      @fields.each do |field, value_of|
        GameProtocolChannel.broadcast_to(stored, { scope: "game", field:, value: value_of.call(stored) })
      end
    end
  end
end
