require "rails_helper"

RSpec.describe "Paper protocol print page" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:roles) { %w[peace sheriff mafia don].map { |code| Role.find_or_create_by!(code:) { |role| role.name = code } } }
  let_it_be(:game) do
    create(:game, competition: create(:competition, :series, name: "Финал серии", parent: create(:competition, name: "Сезон 6")),
                  played_on: Date.new(2025, 12, 17), table_number: 2, judge: "Марина Длиннофамильная", result: "mafia_victory")
  end
  # The fullest sheet a game can give: long names and notes, every foul cell, a will on every row and eight nominees
  # with their voters and a revote on every day.
  let_it_be(:journal) do
    (1..10).each do |seat|
      create(:game_participation, game:, seat:, role_code: "peace", plus: 0.25, minus: 0.75, notes: "Примечание судьи на несколько строк",
                                  player: create(:player, name: "Константин Константинопольский #{seat}"))
      3.times { create(:game_protocol_event, game:, kind: "foul", target_seats: [ seat ]) }
      create(:game_protocol_event, game:, kind: "tech", target_seats: [ seat ])
      create(:game_protocol_event, game:, kind: "will", actor_seat: seat, text: "Длинное завещание с планом на весь стол",
                                   metadata: { "sheriff" => seat % 10 + 1, "red" => [ 1, 2, 3 ].excluding(seat), "black" => [ 8, 9, 10 ].excluding(seat) })
    end
    6.times do |day|
      seats = (1..[ 8, 8, 8, 8, 5, 3 ][day]).to_a
      seats.each { |seat| create(:game_protocol_event, game:, kind: "nominate", day_number: day, actor_seat: seat % 10 + 1, target_seats: [ seat ]) }
      2.times do
        seats.each { |seat| create(:game_protocol_event, game:, kind: "vote", day_number: day, target_seats: [ seat ], metadata: { "voters" => [ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 ] }) }
        create(:game_protocol_event, game:, kind: "round_closed", day_number: day, metadata: { "outcome" => "repeat", "leaders" => seats })
      end
    end
    create(:game_protocol_event, game:, kind: "game_finished", day_number: 6, metadata: { "result" => "mafia_victory" })
  end

  let(:printed_pages) do
    pdf = Base64.decode64(page.driver.browser.execute_cdp("Page.printToPDF", preferCSSPageSize: true)["data"])
    pdf.scan(%r{/Type\s*/Page(?!s)}).size
  end

  before do
    sign_in judge
    visit paper_judge_protocol_path(game)
    expect(page).to have_css("#paper-protocol")
  end

  it "prints on a single A4 sheet even when every cell is filled" do
    expect(printed_pages).to eq(1)
  end

  context "when the judge presses the print button" do
    before do
      expect_controllers_connected
      page.execute_script("window.printed = 0; window.print = () => { window.printed += 1 }")
      click_button I18n.t("paper_protocols.show.print", locale: :ru)
    end

    it "opens the print dialog" do
      expect(page.evaluate_script("window.printed")).to eq(1)
    end
  end
end
