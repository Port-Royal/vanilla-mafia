module CompetitionsHelper
  SUMMARY_SUITS = { "peace_victory" => "heart", "mafia_victory" => "spade" }.freeze

  def win_percentage(player)
    return 0.0 if player.games_count.zero?

    (player.wins_count.to_f / player.games_count * 100).round(1)
  end

  # A season is split into series; every other parent kind (tournament, …) into stages.
  def children_label(competition, count: nil)
    scope = "competitions.redesign.children.#{competition.season? ? "series" : "stages"}"
    return t("#{scope}.label") if count.nil?

    t("#{scope}.count", count:)
  end

  def competition_dates(competition)
    if competition.ended_on.nil?
      return "" if competition.started_on.nil?

      return t("competitions.redesign.since", date: format_date(competition.started_on))
    end

    [ competition.started_on, competition.ended_on ].compact.map { |date| format_date(date) }.join(" – ")
  end

  # A game cell of the summary table: the club's sheets show a zero score as a dash.
  def summary_score(value)
    value.zero? ? "-" : format_score(value)
  end

  def nomination_points(value)
    value.positive? ? "+#{format_score(value)}" : format_score(value)
  end

  # A video without a title is named by its place in the list, or plainly "Video" when it is the only one.
  def competition_video_label(video, number:, total:)
    return video.title if video.title
    return t("competitions.redesign.video") if total == 1

    t("competitions.redesign.video_numbered", number:)
  end

  # The winner's suit in a game's header: a heart when the town won, a spade when the mafia did, none otherwise.
  def summary_suit(game)
    SUMMARY_SUITS[game.result]
  end
end
