# The place column of a leaf competition's table: players with equal totals share one place, shown as "6/7".
# Expects the players already sorted by total, as CompetitionRanking.leaf_sort_key does.
class CompetitionPlaces
  Place = Data.define(:label, :players)

  def self.call(players_sorted, participations_by_player)
    totals = players_sorted.index_with { |player| participations_by_player.fetch(player).sum(&:total) }
    first = 1

    players_sorted.chunk_while { |player, next_player| totals.fetch(player) == totals.fetch(next_player) }.map do |players|
      places = (first...first + players.size).to_a
      first += players.size
      Place.new(label: places.join("/"), players:)
    end
  end
end
