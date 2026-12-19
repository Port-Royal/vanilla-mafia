# The club's paper protocol blank, filled from a game the live protocol kept from the deal to the result: the header, a
# row per seat, the best moves, the shots and a voting block per day. The blank is printed for the club's records, so
# whatever neither the journal nor the protocol form recorded stays blank, as it would on paper.
class PaperProtocol
  VOTINGS = 6
  SHOT_CELLS = 12
  POINTS = { "win" => 1, "lose" => 0, "draw" => 0 }.freeze
  # A day's voting block opens with its first nomination, or with the vote skipped for want of one; the day's later
  # events fill it in.
  VOTING_OPENERS = %w[nominate vote_skipped].freeze
  NO_SANCTIONS = { fouls: 0, tech: 0 }.freeze

  Header = Data.define(:tournament, :stage, :played_on, :table_number, :game_number, :judge)
  Row = Data.define(:seat, :name, :role_code, :fouls, :tech, :points, :plus, :minus, :out, :removed_by, :notes, :will) do
    def self.empty(seat)
      new(seat:, **(members - [ :seat ]).index_with(nil))
    end
  end
  Will = Data.define(:sheriff, :wheel, :red, :black, :text)
  BestMove = Data.define(:seat, :seats)
  # A nominee of a round: who nominated them (the main round only) and who voted for them, nil before any vote.
  Candidate = Data.define(:seat, :nominated_by, :voters)
  # `left`: the seats the vote sent out, empty when it sent nobody, nil when the day ended undecided.
  Voting = Data.define(:number, :candidates, :revote, :lift_voters, :left)

  # Only a game the live protocol finished is kept in its journal from start to end; one finished on the paper form
  # has no record of its votes and shots.
  def self.available?(game)
    !game.in_progress? && game.game_protocol_events.exists?(kind: "game_finished")
  end

  # The ids of the games of a list that have a paper protocol, in one query.
  def self.available_ids(games)
    GameProtocolEvent.where(game: games.reject(&:in_progress?), kind: "game_finished").pluck(:game_id).to_set
  end

  def initialize(game)
    @game = game
    @events = game.game_protocol_events.order(:position).to_a
  end

  def header
    competition = @game.competition
    Header.new(tournament: competition.root.name, stage: (competition.name if competition.parent_id), played_on: @game.played_on,
               table_number: @game.table_number, game_number: @game.game_number, judge: @game.judge)
  end

  def winner
    @game.result
  end

  def rows
    journal = { fouls: @game.public_fouls, departures:, wills: }
    filled = @game.seated_participations.to_h { |participation| [ participation.seat, row(participation, **journal) ] }
    GameProtocolEvent::SEATS.map { |seat| filled.fetch(seat) { Row.empty(seat) } }
  end

  # The best move of the first night's victim. The zero day's one has its own line.
  def best_move
    best_move_of(best_moves.find { |event| event.day_number.positive? })
  end

  # The best move of the player voted out alone in the zero circle (4.4.20).
  def day_best_move
    best_move_of(best_moves.find { |event| event.day_number.zero? })
  end

  # A cell per night: the seat shot, or :miss.
  def shots
    cells = Array.new(SHOT_CELLS)
    @game.public_shots.each do |shot|
      night = shot.fetch(:night)
      cells[night - 1] = shot.fetch(:target_seat) || :miss if night <= SHOT_CELLS
    end
    cells
  end

  # A block per day from the zero one, nil for a day without a nomination or a vote.
  def votings
    days = {}
    @events.each do |event|
      days[event.day_number] ||= DayVoting.new(event.day_number + 1) if VOTING_OPENERS.include?(event.kind)
      day = days[event.day_number]
      day.apply(event) if day
    end
    Array.new(VOTINGS) do |number|
      day = days[number]
      day.voting if day
    end
  end

  private

  def row(participation, fouls:, departures:, wills:)
    seat = participation.seat
    sanctions = fouls.fetch(seat, NO_SANCTIONS)
    Row.new(seat:, name: participation.player.name, role_code: participation.role_code, fouls: sanctions.fetch(:fouls), tech: sanctions.fetch(:tech),
            points: POINTS[participation.result], plus: extra_points(participation), minus: participation.minus, out: departures.key?(seat),
            removed_by: departures[seat], notes: participation.notes, will: wills[seat])
  end

  # The blank has no column for the best move's points, so judges add them into the extra points.
  def extra_points(participation)
    participation.plus.to_d + participation.best_move.to_d
  end

  # The seats still out at the end, with what removed each removed player: the sanction that did, or "removed" for
  # the judge's own decision. Players killed or voted out have nil.
  def departures
    @events.each_with_object({}) do |event, out|
      case event.kind
      when "player_left" then out.merge!(event.target_seats.index_with(removal(event.metadata)))
      when "player_restored" then out.except!(*event.target_seats)
      end
    end
  end

  def removal(metadata)
    reason = metadata.fetch("reason")
    metadata.fetch("sanction", reason) if reason == "removed"
  end

  # Wills written before their parts were stored are only text.
  def wills
    @events.select { |event| event.kind == "will" }.to_h do |event|
      metadata = event.metadata
      will = Will.new(sheriff: metadata["sheriff"], wheel: metadata["wheel"], red: metadata.fetch("red", []), black: metadata.fetch("black", []),
                      text: event.text)
      [ event.actor_seat, will ]
    end
  end

  # A best move without seats means the player named none.
  def best_moves
    @events.select { |event| event.kind == "best_move" && event.target_seats.any? }
  end

  def best_move_of(event)
    BestMove.new(seat: event.actor_seat, seats: event.target_seats) if event
  end
end
