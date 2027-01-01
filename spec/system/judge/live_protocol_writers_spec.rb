require "rails_helper"
require "net/http"

# One writer per game, with two real writers: this browser on the web live protocol and a MafHost device writing
# through the API of the same running server. The test cable adapter delivers in process like the async one, so the
# page hears LiveProtocolChannel for real.
RSpec.describe "Live protocol: one writer per game" do
  let_it_be(:admin) { create(:user, :admin, player: create(:player, name: "Mr. Wolf")) }
  let_it_be(:token) { create(:api_token, user: admin, name: "Pixel 8") }
  let_it_be(:roles) { %w[don sheriff mafia peace].map { |code| create(:role, code: code) } }
  let_it_be(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }

  let(:game) { create(:game) }
  let!(:seats) { (1..10).map { |seat| create(:game_participation, game:, seat:, role_code: nil) } }

  let(:texts) { I18n.t("live_protocols.screen.writer") }
  let(:saved_text) { I18n.t("live_protocols.screen.connection.saved") }
  let(:controller_js) { 'window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("live-protocol"), "live-protocol")' }
  let(:journal_kinds) { -> { game.game_protocol_events.order(:position).pluck(:kind) } }
  let(:note) { ->(id) { { client_id: "mafhost-#{id}", action_id: "mafhost-#{id}", kind: "note", phase: "day", day_number: 0, text: "Заметка #{id}" } } }
  let(:finish) { { client_id: "mafhost-end", action_id: "mafhost-end", kind: "game_finished", phase: "day", day_number: 0, metadata: { result: "draw" } } }
  let(:start_game) do
    lambda do
      press_keys(:return)
      expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
      press_keys("1", "3", "4", "2", :return)
      expect(page).to have_css(".lp-seat--speaking", text: "1")
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    end
  end

  # MafHost, over HTTP to the server the browser talks to.
  def api(method, path, body = nil)
    uri = URI.join(Capybara.current_session.server.base_url, path)
    request = Net::HTTP.const_get(method.to_s.capitalize).new(uri, "Authorization" => "Bearer #{token.value}", "Content-Type" => "application/json")
    request.body = body.to_json if body
    response = Net::HTTP.start(uri.host, uri.port) { |http| http.request(request) }
    [ response.code.to_i, response.body.presence && JSON.parse(response.body) ]
  end

  def mafhost_writes(*events)
    api(:post, "/api/v1/games/#{game.slug}/events", { rules_version: GameProtocolEvent::RULES_VERSION, events: })
  end

  def mafhost_claims(take_over:)
    api(:post, "/api/v1/games/#{game.slug}/writer", { take_over: })
  end

  def mafhost_releases
    api(:delete, "/api/v1/games/#{game.slug}/writer")
  end

  shared_context "with the protocol form in another window" do
    let(:pick_result) { ->(result) { within_window(form_window) { find("input[name='game[result]'][value='#{result}']").click } } }
    let(:form_window) { open_new_window }

    before do
      expect_controller_connected("#live-protocol[data-live-protocol-subscribed]")
      within_window(form_window) do
        visit edit_judge_protocol_path(game)
        expect_controller_connected("[data-protocol-autosave-connected]")
        click_button I18n.t("game_protocols.autosave.toggle_off")
      end
    end

    after { form_window.close }
  end

  before do
    sign_in admin
    visit live_judge_protocol_path(game)
  end

  context "when the web leads and MafHost takes over" do
    before do
      # A take over broadcast before the subscription is confirmed is not heard by a page that writes.
      expect_controller_connected("#live-protocol[data-live-protocol-subscribed] #lp-work")
      start_game.call
    end

    it "refuses MafHost's write while the web leads" do
      expect(mafhost_writes(note.call(1)).then { |status, body| [ status, body.dig("error", "code"), body.dig("error", "details", "writer", "kind") ] })
        .to eq([ 409, "writer_conflict", "web" ])
    end

    it "switches to view only as soon as the channel says MafHost took over" do
      expect(mafhost_claims(take_over: true).first).to eq(200)

      expect(page).to have_css(".lp-writer--lost[role='alert']", text: /Игру забрал MafHost «Pixel 8» в \d{1,2}:\d{2}/)
      expect(page).to have_no_css(".lp-writer--lost .lp-writer-hint")
      expect(page).to have_no_css("#lp-work")
    end

    it "switches to view only on reconnecting when MafHost took over while the channel was down" do
      page.execute_script("#{controller_js}.subscription.consumer.disconnect()")
      expect(page).to have_css("#live-protocol:not([data-live-protocol-subscribed])")
      expect(mafhost_claims(take_over: true).first).to eq(200)
      expect(mafhost_writes(note.call(1)).first).to eq(200)
      expect(page).to have_css("#lp-work")

      page.execute_script("#{controller_js}.subscription.consumer.connect()")
      expect(page).to have_css(".lp-writer--lost[role='alert']", text: /Игру забрал MafHost «Pixel 8» в \d{1,2}:\d{2}/, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-log", text: "Заметка 1")
      expect(page).to have_no_css("#lp-work")
    end

    context "when MafHost takes over and writes while the channel is down, and another tab of this browser takes the game back" do
      before do
        page.execute_script("#{controller_js}.subscription.consumer.disconnect()")
        expect(page).to have_css("#live-protocol:not([data-live-protocol-subscribed])")
        expect(mafhost_claims(take_over: true).first).to eq(200)
        expect(mafhost_writes(note.call(1)).first).to eq(200)
        GameWriterService.new(game, GameWriter::Sender.web(admin, page.evaluate_script("#{controller_js}.writerId"))).claim!(take_over: true)
      end

      it "shows what MafHost wrote on reconnecting" do
        page.execute_script("#{controller_js}.subscription.consumer.connect()")
        expect(page).to have_css(".lp-log", text: "Заметка 1", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect(page).to have_css("#lp-work")
        expect(page).to have_no_css(".lp-writer")
      end

      it "does not write before it has shown that journal, and goes on once the judge says so" do
        press_keys("n", "5")
        expect(page).to have_css(".lp-writer--lost .lp-writer-title", text: texts[:here][:lost], wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect(page).to have_css(".lp-writer--lost .lp-writer-hint", text: "1 действие не успело сохраниться")
        expect(page).to have_css(".lp-log", text: "Заметка 1")
        expect(journal_kinds.call).to eq(%w[deal roles note])

        click_button texts[:here][:take_back]
        within("[role='dialog']") { click_button texts[:here][:take_over] }
        expect(page).to have_no_css(".lp-writer", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        press_keys("n", "5")
        expect(page).to have_css(".lp-chip", text: "5")
        expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect(journal_kinds.call).to eq(%w[deal roles note nominate])
      end
    end

    it "drops the web's next action on the 409, alerts, and gives the game back on take over" do
      page.execute_script("#{controller_js}.subscription.unsubscribe()")
      expect(mafhost_claims(take_over: true).first).to eq(200)

      press_keys("n", "5")
      expect(page).to have_css(".lp-writer--lost[role='alert']", text: /Игру забрал MafHost «Pixel 8» в \d{1,2}:\d{2}/, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-writer--lost .lp-writer-hint", text: "1 действие не успело сохраниться и отброшено. Страница перешла в режим просмотра.")
      expect(page).to have_no_css("#lp-work")
      expect(page).to have_no_css(".lp-chip", text: "5")
      expect(journal_kinds.call).to eq(%w[deal roles])

      expect(mafhost_writes(note.call(1)).first).to eq(200)

      click_button texts[:take_back]
      within("[role='dialog']") do
        expect(page).to have_text("MafHost «Pixel 8» перестанет записывать протокол этой игры.")
        click_button texts[:take_over]
      end
      expect(page).to have_no_css(".lp-writer", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css("#lp-work")
      expect(page).to have_css(".lp-log", text: "Заметка 1")

      expect(mafhost_writes(note.call(2)).then { |status, body| [ status, body.dig("error", "details", "writer", "kind") ] }).to eq([ 409, "web" ])

      press_keys("n", "5")
      expect(page).to have_css(".lp-chip", text: "5")
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(journal_kinds.call).to eq(%w[deal roles note nominate])
    end
  end

  context "when a second tab of this browser opens the game while the first has an unsent action" do
    let(:second_tab) { open_new_window }

    before do
      expect_controller_connected("#live-protocol[data-live-protocol-subscribed] #lp-work")
      start_game.call
      page.execute_script("window.onlineFetch = window.fetch; window.fetch = () => Promise.reject(new TypeError('offline'))")
      press_keys("n", "5")
      expect(page).to have_css(".lp-status--bad")
      within_window(second_tab) do
        visit live_judge_protocol_path(game)
        expect_controller_connected("#live-protocol[data-live-protocol-subscribed] #lp-work")
        expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      end
    end

    after { second_tab.close }

    it "records in the second tab only, with the action of the first, until the judge goes on in the first" do
      expect(page).to have_css(".lp-writer[role='status'] .lp-writer-title", exact_text: texts[:here][:moved], wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_no_css("#lp-work")
      within_window(second_tab) { expect(page).to have_css(".lp-chip", text: "5") }
      expect(journal_kinds.call).to eq(%w[deal roles nominate])

      page.execute_script("window.fetch = window.onlineFetch")
      click_button texts[:here][:take_back]
      expect(page).to have_css("#lp-work", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-chip", text: "5")
      within_window(second_tab) do
        expect(page).to have_css(".lp-writer-title", exact_text: texts[:here][:moved], wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      end
    end
  end

  context "when the web leads and the game is finished on the protocol form" do
    before do
      expect_controller_connected("#live-protocol[data-live-protocol-subscribed] #lp-work")
      start_game.call
    end

    include_context "with the protocol form in another window"

    it "stops writing once the form finishes the game and writes again once it is set back in progress" do
      pick_result.call("draw")
      expect(page).to have_css(".lp-writer[role='status']", exact_text: texts[:take_over_finished], wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_no_css("#lp-work")

      pick_result.call("in_progress")
      expect(page).to have_css("#lp-work", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_no_css(".lp-writer")

      press_keys("n", "5")
      expect(page).to have_css(".lp-chip", text: "5")
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(journal_kinds.call).to eq(%w[deal roles nominate])
    end

    it "does not finish the game again with a finish that waited behind a refused action" do
      page.execute_script(<<~JS)
        const fetch = window.fetch
        window.refusing = true
        window.fetch = (url, options = {}) => window.refusing && String(url).endsWith("/live/events") ? Promise.resolve(new Response("{}", { status: 422 })) : fetch(url, options)
      JS
      press_keys("n", "5")
      expect(page).to have_css(".lp-status--bad", exact_text: I18n.t("live_protocols.screen.connection.rejected"))
      press_keys([ :shift, "d" ])
      expect(page).to have_css(".lp-log", text: I18n.t("live_protocols.screen.log.kind_game_finished"))

      pick_result.call("draw")
      expect(page).to have_css(".lp-writer[role='status']", exact_text: texts[:take_over_finished], wait: StimulusHelpers::SERVER_ANSWER_WAIT)

      page.execute_script("window.refusing = false")
      pick_result.call("in_progress")
      expect(page).to have_css("#lp-work", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect([ journal_kinds.call, game.reload.result ]).to eq([ %w[deal roles nominate], "in_progress" ])
    end
  end

  context "when MafHost leads before the page opens" do
    before do
      mafhost_claims(take_over: false)
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-connected]")
    end

    it "shows who leads, follows the journal, and writes after a take over" do
      expect(page).to have_css(".lp-writer[role='status']", text: /Игру ведёт MafHost «Pixel 8» \(Mr. Wolf\) с \d{1,2}:\d{2}/)
      expect(page).to have_css(".lp-writer", text: texts[:read_only_hint])
      expect(page).to have_no_css("#lp-work")

      press_keys(:return)
      expect(journal_kinds.call).to eq([])

      expect(mafhost_writes(note.call(1)).first).to eq(200)
      expect(page).to have_css(".lp-log", text: "Заметка 1", wait: StimulusHelpers::SERVER_ANSWER_WAIT)

      click_button texts[:take_over]
      within("[role='dialog']") { click_button texts[:take_over] }
      expect(page).to have_no_css(".lp-writer", wait: StimulusHelpers::SERVER_ANSWER_WAIT)

      start_game.call
      expect(journal_kinds.call).to eq(%w[note deal roles])
      expect(mafhost_writes(note.call(2)).first).to eq(409)
    end

    # The page's own answer to «Забрать игру» held back until the channel's news of the take over was handled
    # and the keys began a step (#1322): that late answer must not read the journal again and undo the step.
    it "keeps the keys pressed when the channel tells of the take over before its answer" do
      expect(mafhost_writes(note.call(1)).first).to eq(200)
      expect(page).to have_css(".lp-log", text: "Заметка 1", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      page.execute_script(<<~JS)
        const fetch = window.fetch
        window.fetch = (url, options = {}) => {
          const answer = fetch(url, options)
          if (!String(url).endsWith("/writer")) return answer
          answer.then(() => { document.body.dataset.writerAnswered = "true" })
          return new Promise((resolve) => { window.releaseWriterAnswer = () => resolve(answer) })
        }
      JS

      click_button texts[:take_over]
      within("[role='dialog']") { click_button texts[:take_over] }
      expect(page).to have_css("#lp-work", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      press_keys(:return)
      expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
      press_keys("1")
      expect(page).to have_css("body[data-writer-answered]", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      page.execute_script("window.releaseWriterAnswer()")

      press_keys("3", "4", "2", :return)
      expect(page).to have_css(".lp-seat--speaking", text: "1")
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(journal_kinds.call).to eq(%w[note deal roles])
    end

    it "shows the take over as busy until the server answers, then writes" do
      # The request itself is held back, so the channel cannot tell of the take over before the page answers.
      page.execute_script(<<~JS)
        const fetch = window.fetch
        window.fetch = (url, options = {}) => {
          if (!String(url).endsWith("/writer")) return fetch(url, options)
          return new Promise((resolve) => { window.releaseWriterRequest = () => resolve(fetch(url, options)) })
        }
      JS

      click_button texts[:take_over]
      within("[role='dialog']") { click_button texts[:take_over] }
      expect(page).to have_css("[role='dialog'][aria-busy='true'] button[aria-busy='true']:disabled", exact_text: texts[:taking_over])
      expect(page).to have_button(texts[:cancel], disabled: true)
      press_keys(:escape)
      expect(page).to have_css("[role='dialog'][aria-busy='true']")

      page.execute_script("window.releaseWriterRequest()")
      expect(page).to have_no_css("[role='dialog']", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_no_css(".lp-writer")
      expect(page).to have_css("#lp-work")
    end

    it "keeps the question open and says why when the take over cannot reach the server" do
      page.execute_script(<<~JS)
        const fetch = window.fetch
        window.fetch = (url, options = {}) => String(url).endsWith("/writer") ? Promise.reject(new TypeError("offline")) : fetch(url, options)
      JS

      click_button texts[:take_over]
      within("[role='dialog']") { click_button texts[:take_over] }

      within("[role='dialog']") do
        expect(page).to have_css("[role='alert']", exact_text: texts[:take_over_offline])
        expect(page).to have_button(texts[:take_over], disabled: false)
        click_button texts[:cancel]
      end
      expect(page).to have_no_css("[role='dialog']")
      expect(page).to have_css(".lp-writer[role='status']")
      expect(game.reload.game_writer.api_token).to eq(token)
    end

    # The take over gets the server's bare 409 for a finished game (spec/requests/judge/live_protocol_writers_spec.rb)
    # in the browser. Finishing the game for real would race the read the page makes once its channel subscribes: a
    # finished game's journal closes the question.
    it "says the game is finished and offers only to cancel" do
      page.execute_script(<<~JS)
        const fetch = window.fetch
        window.fetch = (url, options = {}) => String(url).endsWith("/writer") ? Promise.resolve(new Response("", { status: 409 })) : fetch(url, options)
      JS

      click_button texts[:take_over]
      within("[role='dialog']") { click_button texts[:take_over] }

      within("[role='dialog']") do
        expect(page).to have_css("[role='alert']", exact_text: texts[:take_over_finished], wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect(page).to have_no_button(texts[:take_over])
        expect(page).to have_button(texts[:cancel])
      end
    end

    it "stays view only when MafHost finishes the game" do
      expect(mafhost_writes(finish).first).to eq(200)

      expect(page).to have_css(".lp-writer[role='status']", exact_text: texts[:take_over_finished], wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-log", text: I18n.t("live_protocols.screen.log.kind_game_finished"))
      expect(page).to have_no_button(texts[:take_over])
      expect(page).to have_no_css("#lp-work")
    end

    context "with the protocol form open in another window" do
      include_context "with the protocol form in another window"

      it "follows the form finishing the game and setting it back in progress" do
        pick_result.call("draw")
        expect(page).to have_css(".lp-writer[role='status']", exact_text: texts[:take_over_finished], wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect(page).to have_no_button(texts[:take_over])

        pick_result.call("in_progress")
        expect(page).to have_css(".lp-writer[role='status']", text: /Игру ведёт MafHost «Pixel 8»/, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect(page).to have_button(texts[:take_over])
        expect(page).to have_no_css("#lp-work")
      end
    end

    it "keeps MafHost as the writer when the take over is cancelled" do
      click_button texts[:take_over]
      within("[role='dialog']") { click_button texts[:cancel] }

      expect(page).to have_css(".lp-writer[role='status']")
      expect(game.reload.game_writer.api_token).to eq(token)
    end
  end

  context "when MafHost released the game before the page opens, and the channel goes down" do
    before do
      expect(mafhost_claims(take_over: true).first).to eq(200)
      expect(mafhost_releases.first).to eq(204)
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-subscribed] #lp-work")
      page.execute_script("#{controller_js}.subscription.consumer.disconnect()")
      expect(page).to have_css("#live-protocol:not([data-live-protocol-subscribed])")
    end

    it "claims the game for the first action when nobody has claimed it since" do
      press_keys(:return)
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_no_css(".lp-writer")
      expect(journal_kinds.call).to eq(%w[deal])
    end

    it "does not write on a journal that misses what MafHost wrote and released since" do
      expect(mafhost_claims(take_over: false).first).to eq(200)
      expect(mafhost_writes(note.call(1)).first).to eq(200)
      expect(mafhost_releases.first).to eq(204)

      press_keys(:return)
      expect(page).to have_css(".lp-writer--lost .lp-writer-hint", text: "1 действие не успело сохраниться", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-log", text: "Заметка 1")
      expect(journal_kinds.call).to eq(%w[note])
    end
  end

  context "when the web reloads with unsent actions" do
    before do
      expect_controller_connected("#live-protocol[data-live-protocol-connected] #lp-work")
      start_game.call
      page.execute_script("window.fetch = () => Promise.reject(new TypeError('offline'))")
      press_keys("n", "5")
      expect(page).to have_css(".lp-status--bad")
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-connected]")
    end

    it "resumes as the same writer and sends its queue" do
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(journal_kinds.call).to eq(%w[deal roles nominate])
      expect(page).to have_no_css(".lp-writer")
      expect(game.reload.game_writer.web_id).to eq(page.evaluate_script("localStorage.getItem('live_protocol_writer_#{game.id}')"))
    end
  end
end
