# The games a host can lead: today's and every game in progress, by table; and one game with its seats and roles.
# Every judge sees every game, as on /judge/protocols: games are not owned by a user.
class Api::V1::GamesController < Api::V1::BaseController
  FILTERS = { "today" => :played_today, "in_progress" => :in_progress }.freeze

  before_action :set_game, only: :show

  def index
    return render_invalid_parameter("filter") unless filter_valid?
    return render_invalid_parameter("table") if params[:table].present? && !table

    games = listed_games.includes(:competition, game_writer: [ :api_token, { user: :player } ]).by_day_and_table.load
    started = GameProtocolEvent.where(game_id: games.map(&:id)).distinct.pluck(:game_id)
    render json: { games: games.map { |game| Api::V1::GameSerializer.new(game, journal_started: started.include?(game.id), viewer: writer_sender).summary } }
  end

  def show
    render json: Api::V1::GameSerializer.new(@game, journal_started: @game.journal_started?, viewer: writer_sender).details
  end

  private

  def filter_valid?
    params[:filter].blank? || FILTERS.key?(params[:filter])
  end

  # Without a filter the list holds both: today's games and every game in progress.
  def listed_games
    games = params[:filter].present? ? Game.public_send(FILTERS.fetch(params[:filter])) : Game.played_today.or(Game.in_progress)
    params[:table].present? ? games.at_table(table) : games
  end

  # Decimal digits only: Integer() would also take "1_0" as 10.
  def table
    number = params[:table].to_s[/\A\d+\z/].to_i
    number if number.positive?
  end

  def render_invalid_parameter(parameter)
    render_error(:unprocessable_content, "invalid_parameter", "Invalid #{parameter}", { parameter: })
  end
end
