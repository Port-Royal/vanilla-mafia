class SaveGameProtocolService
  # `participations`: those written or removed, one per seat, for the overlay to hear of.
  Result = Data.define(:success, :game, :errors, :participations)
  SeatLocked = Class.new(StandardError)
  StageNotSaved = Class.new(StandardError)
  FirstShootTaken = Class.new(StandardError)

  def self.call(game:, game_params:, participations_params:)
    new(game, game_params, participations_params).call
  end

  def initialize(game, game_params, participations_params)
    @game = game
    @game_params = game_params
    @participations_params = participations_params
  end

  def call
    ActiveRecord::Base.transaction do
      @game.assign_attributes(game_attributes)
      @game.save!
      participations = save_participations!
      Result.new(success: true, game: @game, errors: [], participations:)
    end
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique, SeatLocked, StageNotSaved, FirstShootTaken => e
    Result.new(success: false, game: @game, errors: [ e.message ], participations: [])
  # A row the protocol refers to, such as a role, was removed after the validations ran.
  rescue ActiveRecord::InvalidForeignKey
    Result.new(success: false, game: @game, errors: [ I18n.t("game_protocols.stale_data") ], participations: [])
  end

  private

  # The game goes under the selected stage, or under a new one the judge typed. The new stage is created in the
  # protocol's transaction, so a protocol that fails to save leaves no stage behind.
  def game_attributes
    attributes = @game_params.except(:stage_id, :new_stage_name)
    new_stage_name = @game_params[:new_stage_name].presence
    stage_id = @game_params[:stage_id].presence

    if new_stage_name && @game_params[:competition_id].present?
      attributes[:competition_id] = create_stage!(new_stage_name).id
    elsif stage_id
      attributes[:competition_id] = stage_id
    end

    attributes
  end

  def create_stage!(name)
    parent = Competition.find(@game_params[:competition_id])
    parent.children.create!(name:, kind: parent.child_kind)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    raise StageNotSaved, stage_error_message(e)
  end

  # A taken name (caught by validation, or by the slug index when another judge saved the stage first) gets a message
  # that tells the judge what to do; any other invalid stage shows its validation errors.
  def stage_error_message(error)
    return error.message if error.is_a?(ActiveRecord::RecordInvalid) && !error.record.errors.of_kind?(:name, :taken)

    I18n.t("game_protocols.stage_name_taken")
  end

  def save_participations!
    keep_seats_of_journal!
    keep_one_first_shoot!
    newly_seated = assign_seats_to_legacy_participations!

    saved = []
    @participations_params.each do |seat, attrs|
      player_name = attrs[:player_name].to_s.strip
      next if player_name.blank?

      player = Player.find_or_create_by!(name: player_name)
      participation = @game.game_participations.find_or_initialize_by(seat: seat)
      participation.player = player
      participation.assign_attributes(participation_attributes(attrs))
      participation.save!
      saved << participation
    end

    # A participation seated above is loaded again as the form saves or clears its seat. The record that took the seat
    # stands for both writes: it alone knows that the seat changed hands.
    (saved + remove_cleared_seats!).index_by(&:seat).merge(newly_seated.index_by(&:seat)).values
  end

  # Only the posted fields are written. The form of a game kept live posts the seat and the player alone, so the
  # results it does not show keep their stored values.
  def participation_attributes(attrs)
    attributes = attrs.slice(:role_code, :plus, :minus, :best_move)
    attributes[:notes] = attrs[:notes].presence if attrs.key?(:notes)
    status = attrs[:status]
    attributes[:status] = status if GameParticipation.statuses.key?(status)
    attributes[:first_shoot] = attrs[:first_shoot] == "1" if attrs.key?(:first_shoot) && !journal_started?
    attributes
  end

  # A game has one first killed at most: the player killed on the first night, if the shot did not miss.
  def keep_one_first_shoot!
    marked = @participations_params.values.count { |attrs| attrs[:first_shoot] == "1" }
    raise FirstShootTaken, I18n.t("game_protocols.first_shoot_taken") if marked > 1
  end

  # Once the journal has started, it marks the first killed on a first-night kill and the form cannot change it.
  def journal_started?
    @journal_started = @game.journal_started? unless defined?(@journal_started)
    @journal_started
  end

  # Journal events refer to seats, so the player on a seat is fixed once the journal has started.
  # A legacy participation with no seat was never part of the journal.
  def keep_seats_of_journal!
    return unless journal_started?

    @game.game_participations.where.not(seat: nil).includes(:player).find_each do |participation|
      attrs = @participations_params[participation.seat.to_s]
      name = attrs ? attrs[:player_name].to_s.strip : ""
      raise SeatLocked, I18n.t("game_protocols.seat_locked", seat: participation.seat) if name != participation.player.name
    end
  end

  def assign_seats_to_legacy_participations!
    taken = @game.game_participations.where.not(seat: nil).pluck(:seat)
    free = (1..10).to_a - taken
    seatless = @game.game_participations.where(seat: nil).order(:id).first(free.size)
    seatless.zip(free) { |participation, seat| participation.update!(seat: seat) }
    seatless
  end

  def remove_cleared_seats!
    filled_seats = @participations_params.select { |_, attrs| attrs[:player_name].present? }.keys
    @game.game_participations.where.not(seat: nil).where.not(seat: filled_seats).destroy_all
  end
end
