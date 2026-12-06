class Judge::ProtocolsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_protocol_access!
  before_action :set_game, only: [ :edit, :update, :autosave ]

  def index
    @in_progress_games = Game.in_progress.includes(:competition, game_writer: { user: :player }).ordered.load
    @pagy, finished_games = pagy(Game.finished.includes(:competition).order(newest_first))
    @finished_games = finished_games.load
  end

  def new
    @game = Game.new(played_on: Date.current)
    @game.judge = current_user.player.name if current_user.claimed_player?
    @participations = 10.times.map { |i| GameParticipation.new(seat: i + 1, role_code: "peace") }
    load_form_data
  end

  def create
    @game = Game.new
    @unfinished_game = unfinished_game_at_table
    if @unfinished_game
      @game.assign_attributes(game_params.except(:stage_id, :new_stage_name))
      @participations = build_participations_from_params
      load_form_data
      render :new, status: :unprocessable_content
      return
    end

    result = save_protocol

    if result.success
      redirect_to after_create_path(@game), notice: t("game_protocols.create.success")
    else
      @participations = build_participations_from_params
      load_form_data
      flash.now[:error] = result.errors.join(", ")
      render :new, status: :unprocessable_content
    end
  end

  def edit
    @participations = load_participations
    load_form_data
    load_live_log
  end

  # The new protocol form asks which number comes next at its competition, day and table.
  def next_game_number
    competition_id = params[:competition_id].presence
    played_on = requested_played_on
    return render(json: { last: nil, next: nil, hint: nil }) unless competition_id && played_on

    last = Game.last_number_at(competition_id:, played_on:, table: requested_table)
    hint = t("game_protocols.next_game_number.hint", number: last) if last
    render json: { last:, next: last.to_i + 1, hint: }
  end

  def autosave
    roles_were_public = @game.roles_public?
    was_in_progress = @game.in_progress?
    result = AutosaveGameProtocolService.call(
      game: @game,
      scope: params[:scope],
      field: params[:field],
      value: params[:value],
      seat: params[:seat]
    )

    if result.success
      broadcast_protocol_update
      broadcast_phase_change(was_in_progress)
      broadcast_role_visibility_change(roles_were_public)

      render json: { success: true }
    else
      render json: { success: false, errors: result.errors }, status: :unprocessable_content
    end
  end

  def update
    roles_were_public = @game.roles_public?
    was_in_progress = @game.in_progress?
    result = save_protocol

    if result.success
      broadcast_phase_change(was_in_progress)
      broadcast_role_visibility_change(roles_were_public)
      redirect_to after_save_path(@game), notice: t("game_protocols.update.success")
    else
      @participations = build_participations_from_params
      load_form_data
      load_live_log
      flash.now[:error] = result.errors.join(", ")
      render :edit, status: :unprocessable_content
    end
  end

  private

  # Newest first; a game saved without a date goes last rather than out of sight.
  def newest_first
    [ Game.arel_table[:played_on].desc.nulls_last, { game_number: :desc, id: :desc } ]
  end

  def broadcast_protocol_update
    return unless publicly_broadcastable?

    payload = { scope: params[:scope], field: params[:field], value: params[:value] }
    payload[:seat] = params[:seat].to_i if params[:seat].present?
    GameProtocolChannel.broadcast_to(@game, payload.merge(competition_payload))
  end

  # The overlay shows the competition by name, not by id. Picking a stage changes the competition too.
  def competition_payload
    return {} unless params[:field].in?(%w[competition_id stage_id])

    { field: "competition", value: @game.competition.name }
  end

  # GameProtocolChannel admits anyone while the game runs. hide_roles reaches the overlay
  # through broadcast_role_visibility_change, which knows whether roles are really public.
  def publicly_broadcastable?
    case params[:field]
    when "role_code" then @game.roles_public?
    when "hide_roles" then false
    else true
    end
  end

  # The overlay switches OBS scenes on the phase. Setting or clearing the result here moves it to
  # or from "finished" without a journal write, so it goes out from here.
  def broadcast_phase_change(was_in_progress)
    return if @game.in_progress? == was_in_progress

    GameProtocolChannel.broadcast_to(@game, { scope: "phase", phase: @game.overlay_phase })
  end

  def broadcast_role_visibility_change(roles_were_public)
    return if @game.roles_public? == roles_were_public

    if @game.roles_public?
      BroadcastOverlayRolesService.call(game: @game)
    else
      GameProtocolChannel.broadcast_to(@game, { scope: "game", field: "hide_roles", value: "1" })
      GameProtocolChannel.broadcast_to(@game, { scope: "checks", checks: [] })
    end
  end

  # A game left in progress on a past day blocks its table: the judge sets its result first, so the
  # table overlay never has two games competing for "current".
  def unfinished_game_at_table
    table = game_params[:table_number].present? ? game_params[:table_number].to_i : Game::DEFAULT_TABLE
    Game.unfinished_from_past_day.at_table(table).order(:played_on, :id).first
  end

  def requested_played_on
    Date.iso8601(params[:played_on])
  rescue Date::Error
    nil
  end

  # A blank table is table 1, as for games saved without one.
  def requested_table
    Integer(params[:table_number], exception: false) || Game::DEFAULT_TABLE
  end

  def after_create_path(game)
    return live_judge_protocol_path(game) if game.in_progress? && FeatureToggle.enabled?("live_protocol")

    after_save_path(game)
  end

  def after_save_path(game)
    game.in_progress? ? edit_judge_protocol_path(game) : game_path(game)
  end

  def require_protocol_access!
    head :not_found unless current_user.can_manage_protocols?
  end

  def set_game
    @game = Game.find_by!(slug: params[:id])
  end

  def load_form_data
    @competitions = Competition.roots.running.ordered
    @stages_by_competition = Competition.where(parent_id: @competitions.select(:id)).ordered.group_by(&:parent_id)
    @roles = Role.all
    @players = Player.order(:name)
  end

  # A finished game keeps its live protocol for the judge filling the scores. The texts are the
  # live screen's, summary included, since the game is over. The stored result decides: after a
  # failed save @game carries the submitted one.
  def load_live_log
    return if @game.attribute_in_database(:result) == "in_progress"

    events = @game.game_protocol_events.order(:position)
    return if events.empty?

    @live_log = { players: @game.live_protocol_players, events:, texts: t("live_protocols.screen") }
  end

  def game_params
    params.require(:game).permit(:game_number, :played_on, :name, :result, :judge, :table_number, :games_total, :hide_roles, :hide_game_info, :hide_table_info, :hide_host_state, :competition_id, :stage_id, :new_stage_name)
  end

  # A new stage the judge typed is created in the same transaction as the protocol, so a protocol that fails to save
  # leaves no stage behind. When the stage cannot be created (its name is taken under that competition, or another
  # judge saved the same stage a moment earlier), the form comes back with the error. Either way the form keeps the
  # entered fields, stage name included, as for any invalid protocol.
  def save_protocol
    result = nil
    ActiveRecord::Base.transaction do
      result = SaveGameProtocolService.call(game: @game, game_params: resolve_competition(game_params), participations_params:)
      raise ActiveRecord::Rollback unless result.success
    end
    keep_entered_stage if !result.success && game_params[:new_stage_name].present?
    result
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    keep_entered_stage
    SaveGameProtocolService::Result.new(success: false, game: @game, errors: [ stage_error_message(e) ])
  end

  # The rolled back stage is gone: the form shows its parent competition and the typed name again.
  def keep_entered_stage
    @game.assign_attributes(game_params.except(:stage_id, :new_stage_name))
    @new_stage_name = game_params[:new_stage_name]
  end

  # A taken name (caught by validation, or by the slug index when another judge saved the stage first) gets a message
  # that tells the judge what to do; any other invalid stage shows its validation errors.
  def stage_error_message(error)
    return error.message if error.is_a?(ActiveRecord::RecordInvalid) && !error.record.errors.of_kind?(:name, :taken)

    t("game_protocols.stage_name_taken")
  end

  def resolve_competition(gp)
    resolved = gp.except(:stage_id, :new_stage_name)
    new_stage_name = gp[:new_stage_name].presence
    stage_id = gp[:stage_id].presence

    if new_stage_name && gp[:competition_id].present?
      parent = Competition.find(gp[:competition_id])
      stage = parent.children.create!(name: new_stage_name, kind: parent.child_kind)
      resolved[:competition_id] = stage.id
    elsif stage_id
      resolved[:competition_id] = stage_id
    end

    resolved
  end

  def participations_params
    permitted_keys = (1..10).map { |i| [ i.to_s, [ :player_name, :role_code, :plus, :minus, :best_move, :notes, :status ] ] }
    params.require(:participations).permit(permitted_keys.to_h)
  end

  def load_participations
    all = @game.game_participations.includes(:player, :role).order(:seat, :id)
    seated = all.select(&:seat).index_by(&:seat)

    unseated = all.reject(&:seat)
    free_seats = (1..10).to_a - seated.keys
    unseated.each_with_index do |gp, idx|
      break unless free_seats[idx]

      gp.seat = free_seats[idx]
      seated[gp.seat] = gp
    end

    (1..10).map { |seat| seated[seat] || GameParticipation.new(seat: seat) }
  end

  def build_participations_from_params
    pp = participations_params
    10.times.map do |i|
      seat = i + 1
      attrs = pp[seat.to_s] || {}
      gp = GameParticipation.new(seat: seat)

      player_name = attrs[:player_name].presence
      if player_name
        gp.player = Player.find_by(name: player_name) || Player.new(name: player_name)
      end

      gp.role_code = attrs[:role_code].presence
      gp.plus = attrs[:plus].presence
      gp.minus = attrs[:minus].presence
      gp.best_move = attrs[:best_move].presence
      gp.notes = attrs[:notes].presence
      gp.status = attrs[:status] if GameParticipation.statuses.key?(attrs[:status].to_s)
      gp
    end
  end
end
