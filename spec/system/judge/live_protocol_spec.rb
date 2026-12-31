require "rails_helper"

RSpec.describe "Live protocol console" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:roles) { %w[don sheriff mafia peace].map { |code| create(:role, code: code) } }
  let_it_be(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let!(:seats) { (1..10).map { |seat| create(:game_participation, game:, seat:, role_code: nil, player: create(:player, name: "Игрок#{seat}")) } }

  # The deal first, then the roles typed as the don, two mafia and the sheriff.
  let(:start_game) do
    lambda do
      press_keys(:return)
      expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
      press_keys("1", "3", "4", "2", :return)
      expect(page).to have_css(".lp-seat--speaking", text: "Игрок1")
    end
  end

  # Finishing the game sends it to the server first and opens its protocol only then: the protocol page is there
  # once its own controller has connected.
  let(:expect_protocol_page) do
    lambda do
      expect_controller_connected("[data-protocol-autosave-connected]")
      expect(page).to have_current_path(edit_judge_protocol_path(game))
    end
  end

  before do
    sign_in admin
    visit live_judge_protocol_path(game)
    expect_controller_connected("#live-protocol[data-live-protocol-connected] #lp-work")
  end

  it "plays a short game from the keyboard" do
    start_game.call
    press_keys("n", "3", :space, "n", "4", "v")
    expect(page).to have_css(".lp-vote--now")
    expect(page).to have_css(".lp-not-voted", exact_text: I18n.t("live_protocols.screen.vote.not_voted", seats: "1, 2, 3, 4, 5, 6, 7, 8, 9, 10"))
    press_keys("1", "2", "5", "6", "7", "8")
    expect(page).to have_css(".lp-not-voted", exact_text: I18n.t("live_protocols.screen.vote.not_voted", seats: "3, 4, 9, 10"))
    press_keys(:return)
    expect(page).to have_text(I18n.t("live_protocols.screen.best.eyebrow"))
    press_keys(:return)
    expect(page).to have_css("#lp-will")
    press_keys(:return)
    expect(page).to have_text(I18n.t("live_protocols.screen.night.shot"))
    press_keys("x", "1", "x", "4")
    expect(page).to have_text(I18n.t("live_protocols.screen.results.peace_victory"))
    press_keys("q")
    expect_protocol_page.call
    expect(game.reload.result).to eq("peace_victory")
  end

  # :enter is the numpad Enter on purpose (key actions send it as NumpadEnter); the main Enter is :return.
  it "confirms with the numpad Enter" do
    press_keys(:enter)
    expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
    press_keys("1", "3", "4", "2", :enter)
    expect(page).to have_css(".lp-seat--speaking", text: "Игрок1")
    press_keys("n", "3", :space, "n", "4", "v", "1", "2", "5", "6", "7", "8", :enter)
    expect(page).to have_text(I18n.t("live_protocols.screen.best.eyebrow"))
    press_keys(:enter)
    expect(page).to have_css("#lp-will")
    press_keys(:enter)
    expect(page).to have_text(I18n.t("live_protocols.screen.night.shot"))
  end

  it "shows the sheet in its tab" do
    start_game.call
    click_button I18n.t("live_protocols.screen.sheet.title")
    expect(page).to have_css(".lp-sheet", text: I18n.t("live_protocols.screen.sheet.shots"))
    click_button I18n.t("live_protocols.screen.log.title")
    expect(page).to have_css(".lp-log")
  end

  context "with a finished game" do
    before do
      start_game.call
      press_keys("s", "4", :return)
      press_keys([ :shift, "d" ])
      expect_protocol_page.call
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-connected]")
      expect(page).to have_text(I18n.t("live_protocols.screen.finish.done"))
    end

    it "shows the chosen player's blocks" do
      press_keys("4")
      expect(page).to have_css(".lp-filter", text: "4 Игрок4")
      expect(page).to have_text(I18n.t("live_protocols.screen.filter.received"))
    end

    it "reads 0 as seat 10" do
      press_keys("0")
      expect(page).to have_css(".lp-filter", text: "10 Игрок10")
    end

    it "drops the filter on Esc" do
      press_keys("4", :escape)
      expect(page).to have_no_css(".lp-filter")
    end

    it "picks the player by mouse" do
      find("[data-seat='4']").click
      expect(page).to have_css(".lp-filter", text: "4 Игрок4")
    end

    it "sums up the game until a player is picked" do
      expect(page).to have_css(".lp-summary", text: I18n.t("live_protocols.screen.summary.departures"))
    end

    it "sums up the chosen player" do
      press_keys("4")
      expect(page).to have_css("[data-summary-seat='4']", text: I18n.t("live_protocols.screen.summary.received_suspect"))
    end

    it "ignores Ctrl+Z and offers no record to delete" do
      press_keys([ :control, "z" ], "4")
      expect(page).to have_css(".lp-filter", text: "4 Игрок4")
      expect(page).to have_css(".lp-status", exact_text: I18n.t("live_protocols.screen.connection.saved"))
      expect(page).to have_no_css("[data-delete]", visible: :all)
    end

    it "picks the player in the picker" do
      find(".lp-pick", text: "Игрок7").click
      expect(page).to have_css("[data-summary-seat='7']")
    end
  end

  context "with a game finished on the protocol form partway through the journal" do
    let(:journal_kinds) { -> { game.game_protocol_events.order(:position).pluck(:kind) } }

    before do
      start_game.call
      press_keys("f", "5", "n", "6")
      expect(page).to have_css(".lp-chip", text: "6")
      expect(page).to have_css(".lp-status", exact_text: I18n.t("live_protocols.screen.connection.saved"), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      game.update!(result: "peace_victory")
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-subscribed]")
    end

    it "shows the log and the summary without the console" do
      expect(page).to have_css(".lp-headline", exact_text: I18n.t("live_protocols.screen.finish.done"))
      expect(page).to have_css(".lp-log", text: I18n.t("live_protocols.screen.log.kind_nominate"))
      expect(page).to have_css(".lp-summary")
      expect(page).to have_no_css(".lp-act, .lp-writer, [data-delete], [data-cancel]", visible: :all)
    end

    it "writes nothing from the keyboard and still picks a player" do
      press_keys([ :control, "z" ], "f", "n", "4")
      expect(page).to have_css("[data-summary-seat='4']")
      expect(page).to have_css(".lp-status", exact_text: I18n.t("live_protocols.screen.connection.saved"))
      expect(journal_kinds.call).to eq(%w[deal roles foul nominate])
    end
  end

  it "does not filter during the game" do
    start_game.call
    press_keys("4")
    expect(page).to have_no_css(".lp-filter")
  end

  it "reads 0 as seat 10" do
    start_game.call
    press_keys("n", "0")
    expect(page).to have_css(".lp-chip", text: "10")
  end

  it "cancels the pending action on Esc" do
    start_game.call
    press_keys("n", :escape, "3")
    expect(page).to have_text(I18n.t("live_protocols.screen.errors.choose_action"))
  end

  it "writes nothing for a number with no action" do
    start_game.call
    press_keys("3")
    expect(page).to have_no_css(".lp-chip")
  end

  it "works by mouse" do
    start_game.call
    click_button I18n.t("live_protocols.screen.actions.nominate")
    find("[data-seat='5']").click
    expect(page).to have_css(".lp-chip", text: "5")
  end

  context "when roles are hidden by day" do
    before { start_game.call }

    it "keeps them out of the DOM" do
      expect(page).to have_no_css("[data-role]")
    end

    it "shows them while H is held" do
      page.driver.browser.action.key_down("h").perform
      expect(page).to have_css("[data-role='don']")
      page.driver.browser.action.key_up("h").perform
      expect(page).to have_no_css("[data-role]")
    end

    it "hides them when the window loses focus" do
      page.driver.browser.action.key_down("h").perform
      expect(page).to have_css("[data-role='don']")
      page.execute_script("window.dispatchEvent(new Event('blur'))")
      expect(page).to have_no_css("[data-role]")
      page.driver.browser.action.key_up("h").perform
    end

    it "does not redraw on the auto repeat of H" do
      page.driver.browser.action.key_down("h").perform
      expect(page).to have_css("[data-role='don']")
      page.execute_script("document.getElementById('lp-work').dataset.kept = 'yes'")
      page.execute_script("document.dispatchEvent(new KeyboardEvent('keydown', { code: 'KeyH', repeat: true, bubbles: true }))")
      expect(page.evaluate_script("document.getElementById('lp-work').dataset.kept")).to eq("yes")
      page.driver.browser.action.key_up("h").perform
    end
  end

  it "opens a finished game read-only with everything revealed" do
    start_game.call
    press_keys([ :shift, "d" ])
    expect_protocol_page.call
    visit live_judge_protocol_path(game)
    expect_controller_connected("#live-protocol[data-live-protocol-connected]")
    expect(page).to have_css("[data-role='don']")
    expect(page).to have_text(I18n.t("live_protocols.screen.finish.done"))
  end

  it "puts seat numbers in the log on their role colours only once the roles are open" do
    start_game.call
    press_keys("n", "5")
    expect(page).to have_css(".lp-entry", text: "5")
    expect(page).to have_no_css(".lp-sn")
    press_keys([ :shift, "d" ])
    expect_protocol_page.call
    visit live_judge_protocol_path(game)
    expect_controller_connected("#live-protocol[data-live-protocol-connected]")
    expect(page).to have_css(".lp-a .lp-sn--black", exact_text: "1")
    expect(page).to have_css(".lp-entry .lp-sn--red", exact_text: "5")
  end

  context "with a will put together from the keyboard" do
    let(:leaving) { ->(key) { I18n.t("live_protocols.screen.leaving.#{key}") } }
    let(:will_entry) do
      "#{leaving.call(:red)}: 2, 3; #{leaving.call(:black)}: 4; #{leaving.call(:sheriff)}: 9; #{leaving.call(:wheel)}: 8; " \
        "#{leaving.call(:plan)}: стреляйте в 4"
    end

    before do
      start_game.call
      press_keys("v", "5", :return, :return)
      expect(page).to have_text(I18n.t("live_protocols.screen.best.eyebrow"))
      press_keys(:return)
      expect(page).to have_css("#lp-will")
      press_keys("s", "9", "w", "8", "r", "2", "3", :return, "m", "4", :return, "t")
      expect(page.evaluate_script("document.activeElement.id")).to eq("lp-will")
      find_by_id("lp-will").send_keys("стреляйте в 4", :return)
      expect(page).to have_css(".lp-entry", text: will_entry)
      expect(page).to have_css(".lp-status", exact_text: I18n.t("live_protocols.screen.connection.saved"), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    end

    it "saves its parts" do
      expect(game.game_protocol_events.find_by(kind: "will").metadata).to eq("sheriff" => 9, "wheel" => 8, "red" => [ 2, 3 ], "black" => [ 4 ])
    end

    it "shows it again after a reload" do
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-connected]")
      expect(page).to have_css(".lp-entry", text: will_entry)
    end
  end

  it "undoes a whole action group with Ctrl+Z" do
    start_game.call
    press_keys("g", "5", "g", "5")
    expect(page).to have_css(".lp-seat--out", text: "Игрок5")
    press_keys([ :control, "z" ])
    expect(page).to have_no_css(".lp-seat--out")
  end

  it "steps back through the roles into the deal with Ctrl+Z" do
    start_game.call
    press_keys([ :control, "z" ])
    expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
    press_keys([ :control, "z" ])
    expect(page).to have_text(I18n.t("live_protocols.screen.deal.title"))
  end

  it "types the roles as the don, two mafia and the sheriff" do
    start_game.call
    press_keys([ :shift, "d" ])
    expect_protocol_page.call
    expect(seats.first(4).map { |seat| seat.reload.role_code }).to eq(%w[don sheriff mafia mafia])
  end

  context "with roles from the form" do
    before do
      { 1 => "don", 2 => "sheriff", 3 => "mafia", 4 => "mafia" }.each { |seat, code| seats[seat - 1].update!(role_code: code) }
      seats[4..].each { |seat| seat.update!(role_code: "peace") }
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-connected]")
    end

    it "keeps them after confirm and Ctrl+Z" do
      expect(page).to have_css("[data-role='don']")
      press_keys(:return)
      expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
      press_keys(:return)
      expect(page).to have_no_css("[data-role]")
      press_keys([ :control, "z" ])
      expect(page).to have_css("[data-role='don']")
      expect(page).to have_css("[data-seat='1'] [data-role='don']")
    end
  end
end
