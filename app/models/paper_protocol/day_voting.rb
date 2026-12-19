# One day's voting block of the paper protocol, replayed from that day's journal events the way rounds() of
# live_protocol/game_sheet.js reads them: the nominees in nomination order, the main round's votes, the revote after a
# tie and the lift vote after a tied revote. Of several revotes the blank has room for one: the last, which decided.
class PaperProtocol::DayVoting
  REVOTES = %w[repeat lift].freeze

  def initialize(number)
    @number = number
    @nominations = []
    @rounds = []
  end

  def apply(event)
    case event.kind
    when "nominate" then @nominations << [ event.target_seats.sole, event.actor_seat ]
    when "nomination_cancelled" then @nominations.reject! { |seat, _by| event.target_seats.include?(seat) }
    when "vote" then vote(event)
    when "round_closed" then close_round(event.metadata.fetch("outcome"))
    when "round_cancelled", "vote_skipped" then @left = []
    when "player_left" then @left.concat(event.target_seats) if event.metadata.fetch("reason") == "voted"
    end
  end

  def voting
    PaperProtocol::Voting.new(number: @number, candidates:, revote:, lift_voters:, left: @left)
  end

  private

  # The first vote of the day opens its main round; a tie has opened the revote or the lift the next votes go to. A
  # lift vote names every leader at once.
  def vote(event)
    @rounds << new_round("main") if @rounds.empty?
    round = @rounds.last
    voters = event.metadata.fetch("voters")
    event.metadata["lift"] ? round[:lift] = voters : round.fetch(:votes)[event.target_seats.sole] = voters
  end

  # A tie opens the next round; any other end settles the day, and the seats the vote sent out follow, if any.
  def close_round(outcome)
    if REVOTES.include?(outcome)
      @rounds << new_round(outcome)
    else
      @left = []
    end
  end

  def new_round(type)
    { type:, votes: {} }
  end

  def candidates
    votes = round("main") ? round("main").fetch(:votes) : {}
    @nominations.map { |seat, by| PaperProtocol::Candidate.new(seat:, nominated_by: by, voters: votes[seat]) }
  end

  def revote
    last = @rounds.rfind { |each_round| each_round.fetch(:type) == "repeat" }
    return [] unless last

    last.fetch(:votes).map { |seat, voters| PaperProtocol::Candidate.new(seat:, nominated_by: nil, voters:) }
  end

  # A lift round the vote never reached (cancelled by a removal, or the game decided first) has no voters to note.
  def lift_voters
    lift = round("lift")
    lift[:lift] if lift
  end

  def round(type)
    @rounds.find { |each_round| each_round.fetch(:type) == type }
  end
end
