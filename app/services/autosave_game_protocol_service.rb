class AutosaveGameProtocolService
  Result = Data.define(:success, :errors)

  GAME_FIELDS = %w[game_number played_on name result judge competition_id stage_id table_number games_total hide_roles hide_game_info hide_table_info hide_host_state].freeze
  # The live protocol writes the best move seats. It writes the first killed too, once its journal has started; before
  # that, a game typed in from paper takes it from the form.
  PARTICIPATION_FIELDS = %w[player_name role_code plus minus best_move first_shoot notes status].freeze

  def self.call(game:, scope:, field:, value:, seat: nil)
    new(game, scope, field, value, seat).call
  end

  def initialize(game, scope, field, value, seat)
    @game = game
    @scope = scope
    @field = field
    @value = value
    @seat = seat.to_i
  end

  def call
    case @scope
    when "game"
      update_game_field
    when "participation"
      update_participation_field
    else
      Result.new(success: false, errors: [ "Unknown scope: #{@scope}" ])
    end
  end

  private

  def update_game_field
    return Result.new(success: false, errors: [ "Field not allowed: #{@field}" ]) unless GAME_FIELDS.include?(@field)

    @game.assign_attributes(game_attributes)
    if @game.save
      Result.new(success: true, errors: [])
    else
      Result.new(success: false, errors: @game.errors.full_messages)
    end
  rescue ActiveRecord::InvalidForeignKey
    stale_data
  end

  # The stage select names the game's competition, as on a full protocol submit: the stage itself, or the parent
  # competition through its blank option. A blank stage leaves the competition as it is.
  def game_attributes
    return { @field => @value } unless @field == "stage_id"

    @value.blank? ? {} : { "competition_id" => @value }
  end

  def update_participation_field
    return Result.new(success: false, errors: [ "Field not allowed: #{@field}" ]) unless PARTICIPATION_FIELDS.include?(@field)
    return Result.new(success: false, errors: [ "Invalid seat" ]) unless @seat.in?(1..10)

    if @field == "player_name"
      update_player_name
    else
      update_existing_participation
    end
  end

  def update_player_name
    name = @value.to_s.strip
    return seat_locked if seat_locked?(name)

    if name.blank?
      remove_participation
    else
      upsert_participation(name)
    end
  end

  # Journal events refer to seats, so the player on a seat is fixed once the journal has started.
  def seat_locked?(name)
    return false unless @game.journal_started?

    participation = @game.game_participations.find_by(seat: @seat)
    participation.present? && participation.player.name != name
  end

  def seat_locked
    Result.new(success: false, errors: [ I18n.t("game_protocols.seat_locked", seat: @seat) ])
  end

  def remove_participation
    participation = @game.game_participations.find_by(seat: @seat)
    participation&.destroy!
    Result.new(success: true, errors: [])
  end

  # A player created by name is rolled back when the seat fails, so no seatless player is left behind.
  def upsert_participation(player_name)
    participation = @game.game_participations.find_or_initialize_by(seat: @seat)
    saved = ActiveRecord::Base.transaction do
      participation.player = Player.find_or_create_by!(name: player_name)
      participation.save || raise(ActiveRecord::Rollback)
    end
    if saved
      Result.new(success: true, errors: [])
    else
      Result.new(success: false, errors: participation.errors.full_messages)
    end
  rescue ActiveRecord::InvalidForeignKey
    stale_data
  end

  def update_existing_participation
    participation = @game.game_participations.find_by(seat: @seat)
    return Result.new(success: false, errors: [ "No participation at seat #{@seat}" ]) unless participation

    if @field == "status" && !GameParticipation.statuses.key?(@value)
      return Result.new(success: false, errors: [ "Invalid status: #{@value}" ])
    end
    return update_first_shoot(participation) if @field == "first_shoot"

    save_participation(participation)
  end

  # A game has one first killed: marking a seat takes the mark off the others, as the form's boxes do.
  def update_first_shoot(participation)
    return Result.new(success: false, errors: [ I18n.t("game_protocols.first_shoot_from_journal") ]) if @game.journal_started?

    # A seat that fails to save rolls the other seats' marks back too.
    result = nil
    ActiveRecord::Base.transaction do
      @game.game_participations.where.not(id: participation).update_all(first_shoot: false) if first_shoot?
      result = save_participation(participation)
      raise ActiveRecord::Rollback unless result.success
    end
    result
  end

  def first_shoot?
    ActiveModel::Type::Boolean.new.cast(@value)
  end

  def save_participation(participation)
    participation.assign_attributes(@field => @value)
    if participation.save
      Result.new(success: true, errors: [])
    else
      Result.new(success: false, errors: participation.errors.full_messages)
    end
  rescue ActiveRecord::InvalidForeignKey
    stale_data
  end

  # Validations look the referenced rows up before the write, so a row deleted in between still fails the foreign key.
  def stale_data
    Result.new(success: false, errors: [ I18n.t("game_protocols.stale_data") ])
  end
end
