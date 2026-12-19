require "rails_helper"

RSpec.describe "Season overview" do
  let_it_be(:season) { create(:competition, :season, name: "Сезон 5", slug: "season-5") }
  let_it_be(:series1) { create(:competition, :series, name: "Серия 1", slug: "season-5-series-1", parent: season, position: 1) }
  let_it_be(:series2) { create(:competition, :series, name: "Серия 2", slug: "season-5-series-2", parent: season, position: 2) }
  let_it_be(:game1) { create(:game, competition: series1, game_number: 1, played_on: Date.new(2025, 1, 10), result: "peace_victory") }
  let_it_be(:game2) { create(:game, competition: series1, game_number: 2, played_on: Date.new(2025, 1, 17), result: "mafia_victory") }
  let_it_be(:game3) { create(:game, competition: series2, game_number: 1, played_on: Date.new(2025, 2, 7), result: "draw") }
  let_it_be(:peace) { create(:role, code: "peace") }
  let_it_be(:mafia) { create(:role, code: "mafia") }

  let_it_be(:player1) { create(:player, name: "Алексей") }
  let_it_be(:player2) { create(:player, name: "Борис") }

  before do
    create(:game_participation, game: game1, player: player1, role: peace, plus: 3.0, minus: 0.5)
    create(:game_participation, game: game1, player: player2, role: mafia, plus: 1.0, minus: 1.5)
    create(:game_participation, game: game2, player: player1, role: mafia, plus: 2.0, minus: 1.0)
    create(:game_participation, game: game3, player: player2, role: peace, plus: 4.0, minus: 0.0)

    visit season_path(number: 5)
  end

  it "links to individual games" do
    expect(page).to have_link(href: game_path(game1))
    expect(page).to have_link(href: game_path(game2))
    expect(page).to have_link(href: game_path(game3))
  end

  it "links to child competition pages" do
    expect(page).to have_link(href: competition_path(slug: series1.slug))
    expect(page).to have_link(href: competition_path(slug: series2.slug))
  end

  it "displays player rankings table headers" do
    expect(page).to have_content("Место")
    expect(page).to have_content("Игрок")
    expect(page).to have_content("Рейтинг")
    expect(page).to have_content("Игры")
    expect(page).to have_content("Процент побед")
  end

  it "links player names to their profiles" do
    expect(page).to have_link("Алексей", href: player_path(player1))
    expect(page).to have_link("Борис", href: player_path(player2))
  end

  it "displays player statistics" do
    within("#competition-rating table") do
      expect(page).to have_content("Алексей")
      expect(page).to have_content("Борис")
    end
  end

  # The win rate comes from each game's result and the player's role: a win for the player's team, never a draw.
  it "displays each player's win rate" do
    within("#competition-rating table") do
      expect(find("tr", text: "Алексей")).to have_css("td[data-column='win_rate']", text: "100.0%")
      expect(find("tr", text: "Борис")).to have_css("td[data-column='win_rate']", text: "0.0%")
    end
  end
end
