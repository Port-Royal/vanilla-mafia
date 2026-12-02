# What the table is doing right now, replayed from the journal the way machine.js moves its stage:
# start (nothing recorded yet), deal, day, voting, night or finished. The overlay switches the OBS
# scene on it. The phase written on each event is the stage before it, so the events that move the
# stage on are followed here.
class GameProtocolEvent::Phase
  # Every phase the replay returns, in the order of a game. The OBS help page lists them as scene_… parameters.
  ALL = %w[start deal day voting night finished].freeze
  BLACK_ROLES = %w[don mafia].freeze
  DEAL_STEPS = %w[deal roles].freeze
  NIGHT_STARTERS = %w[vote_skipped round_cancelled].freeze
  REVOTES = %w[repeat lift].freeze

  def self.call(events)
    new.replay(events)
  end

  def initialize
    @phase = "start"
    @dealt = []
    @roles = {}
    @out = []
    @departing = 0
  end

  def replay(events)
    events.each { |event| apply(event) }
    @phase
  end

  private

  def apply(event)
    @phase = event.phase unless @phase == "voting"
    case event.kind
    when *DEAL_STEPS then deal_step(event)
    when "speaker" then @phase = "voting" if event.actor_seat.nil?
    when "round_closed" then close_round(event.metadata)
    when *NIGHT_STARTERS then @phase = "night"
    when "player_left" then @out |= event.target_seats
    when "player_restored" then @out -= event.target_seats
    when "night_closed" then @phase = "day"
    when "leaving_closed" then leaving_closed
    when "game_finished" then @phase = "finished"
    end
  end

  # The zero night is the deal and the roles, in either order; the speeches begin once both are in.
  def deal_step(event)
    @roles = event.metadata["roles"] if event.kind == "roles"
    @dealt << event.kind
    @phase = "day" if (DEAL_STEPS - @dealt).empty?
  end

  # The vote's leaders still in the game give their leaving speeches before the night.
  def close_round(metadata)
    return if REVOTES.include?(metadata["outcome"])

    @departing = metadata["outcome"] == "leave" ? metadata["leaders"].count { |seat| @out.exclude?(seat) } : 0
    @phase = @departing.zero? ? "night" : "day"
  end

  # The last leaving speech after the vote hands over to the night. A speech after the night has
  # nobody departing, and a decided game stays on the speech until the judge records the result.
  def leaving_closed
    @departing -= 1
    @phase = "night" if @departing.zero? && !decided?
  end

  # Mirrors updatePendingResult of machine.js: no blacks left, or no fewer blacks than reds.
  def decided?
    alive = @roles.reject { |seat, _role| @out.include?(seat.to_i) }.values
    blacks = alive.count { |role| BLACK_ROLES.include?(role) }
    blacks.zero? || blacks >= alive.size - blacks
  end
end
