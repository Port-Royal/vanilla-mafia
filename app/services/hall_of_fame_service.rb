class HallOfFameService
  Result = Data.define(:player_entries, :staff_entries)

  # A player's card on the hall of fame page: every award record of theirs, newest competition first.
  Entry = Data.define(:player, :player_awards) do
    def awards_count
      player_awards.size
    end

    # One badge per award: gold awards first, then silver, then regular, each tier in the awards' position order
    # (unplaced awards last, then by id).
    def badges
      player_awards.group_by(&:award)
        .sort_by { |award, _| [ Award.tiers.fetch(award.tier), award.position ? 0 : 1, award.position, award.id ] }
        .map { |award, wins| AwardBadge.new(award:, competitions: wins.filter_map(&:competition)) }
    end
  end

  def self.call
    new.call
  end

  def call
    player_awards = awards_of(Award.for_players)
    staff_awards = awards_of(Award.for_staff)
    @seasons = Competition.roots_by_id((player_awards + staff_awards).map(&:competition_id))

    Result.new(player_entries: entries(player_awards), staff_entries: entries(staff_awards))
  end

  private

  def awards_of(scope)
    PlayerAward
      .includes(:competition, player: { photo_attachment: :blob }, award: { icon_attachment: :blob })
      .where(award: scope)
      .order(Arel.sql("competitions.started_on DESC NULLS LAST"), :id)
      .to_a
  end

  # Players in hall of fame order. Each award record ranks by, in turn:
  # 1. the award's tier: gold, then silver, then regular;
  # 2. its season, the root of the competition it was won in (a record on a series or a stage counts as the season
  #    above it): the latest started first, seasons without a start date after the dated ones, records without a
  #    competition last;
  # 3. the award's place in the hierarchy, Award#position: lowest first, unplaced awards last.
  # Players compare their best records first, then their next-best ones in turn. A player whose records all match the
  # start of another's comes after them, having fewer awards; the name settles what is left, being unique.
  def entries(player_awards)
    player_awards.group_by(&:player)
      .map { |player, records| [ Entry.new(player:, player_awards: records), records.map { |record| rank(record) }.sort ] }
      .sort { |(entry, ranks), (other, other_ranks)| compare(entry, ranks, other, other_ranks) }
      .map(&:first)
  end

  def compare(entry, ranks, other, other_ranks)
    shared = [ ranks.size, other_ranks.size ].min
    (ranks.first(shared) <=> other_ranks.first(shared)).nonzero? ||
      (other_ranks.size <=> ranks.size).nonzero? ||
      entry.player.name <=> other.player.name
  end

  def rank(player_award)
    award = player_award.award
    [ Award.tiers.fetch(award.tier), season_rank(player_award.competition_id), award.position || Float::INFINITY ]
  end

  # Dated seasons rank by their negated day numbers, all below zero, so the latest comes first and the undated ones
  # (zero) and the records without a competition (one) follow.
  def season_rank(competition_id)
    return 1 unless competition_id

    started_on = @seasons.fetch(competition_id).started_on
    started_on ? -started_on.jd : 0
  end
end
