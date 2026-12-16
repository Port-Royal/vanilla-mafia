# Fills the placeholders of a broadcast scene's text from a competition: {competition} and its alias {stage}, {parent},
# {root}, {dates}, {judges} and {kind}. Without a competition they are left empty; an unknown placeholder stays as it
# was typed. The result is plain text, for the page to escape.
class BroadcastScenePlaceholders
  KEYS = %w[competition stage parent root dates judges kind].freeze
  PATTERN = /\{(#{KEYS.join("|")})\}/

  def initialize(competition)
    @competition = competition
    @values = {}
  end

  def call(text)
    text.to_s.gsub(PATTERN) { value(Regexp.last_match(1)) }
  end

  private

  attr_reader :competition

  def value(key)
    return "" if competition.nil?

    @values[key] ||= send(:"#{key}_value")
  end

  def competition_value
    competition.name
  end
  alias stage_value competition_value

  def parent_value
    competition.parent ? competition.parent.name : ""
  end

  def root_value
    competition.root.name
  end

  def dates_value
    started_on, ended_on = competition.started_on, competition.ended_on
    return I18n.t("competitions.redesign.since", date: format_date(started_on)) if ended_on.nil? && started_on

    [ started_on, ended_on ].compact.map { |date| format_date(date) }.join(" – ")
  end

  # Every judge of the competition's games, its stages' included, once each.
  def judges_value
    Game.for_competition(competition.subtree_ids).pluck(:judge)
        .filter_map { |judge| judge.to_s.strip.presence }.uniq.sort.join(", ")
  end

  def kind_value
    I18n.t("activerecord.attributes.competition.kinds.#{competition.kind}")
  end

  def format_date(date)
    DatetimeFormatter.call(date, type: :date)
  end
end
