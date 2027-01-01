require "rails_helper"

RSpec.describe "Live protocol send queue" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:roles) { %w[don sheriff mafia peace].map { |code| create(:role, code: code) } }
  let_it_be(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let!(:seats) { (1..10).map { |seat| create(:game_participation, game:, seat:, role_code: nil) } }

  let(:saved_text) { I18n.t("live_protocols.screen.connection.saved") }
  let(:cut_connection) { -> { page.execute_script("window.realFetch = window.fetch; window.fetch = () => Promise.reject(new TypeError('offline'))") } }
  let(:restore_connection) { -> { page.execute_script("window.fetch = window.realFetch") } }
  let(:journal_kinds) { -> { game.game_protocol_events.order(:position).pluck(:kind) } }

  before do
    sign_in admin
    visit live_judge_protocol_path(game)
    expect_controller_connected("#live-protocol[data-live-protocol-connected] #lp-work")
    press_keys(:return)
    expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
    press_keys("1", "3", "4", "2", :return)
    expect(page).to have_css(".lp-seat--speaking", text: "1")
    expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
  end

  it "writes the journal and the roles to the server" do
    expect([ journal_kinds.call, seats.first.reload.role_code ]).to eq([ %w[deal roles], "don" ])
  end

  it "comes back to the same stage after a reload" do
    press_keys("n", "5")
    expect(page).to have_css(".lp-chip", text: "5")
    expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    visit live_judge_protocol_path(game)
    expect_controller_connected("#live-protocol[data-live-protocol-connected]")
    expect(page).to have_css(".lp-chip", text: "5")
  end

  it "keeps the order of quick actions on the server" do
    press_keys("n", "5", :space, "n", "6", :space, "n", "7")
    expect(page).to have_css(".lp-chip", count: 3)
    expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    expect(game.game_protocol_events.order(:position).where(kind: "nominate").map { |event| event.target_seats.first }).to eq([ 5, 6, 7 ])
  end

  it "shows the loss of connection and catches up" do
    cut_connection.call
    press_keys("n", "5")
    expect(page).to have_css(".lp-status--bad", text: I18n.t("live_protocols.screen.connection.offline"))
    restore_connection.call
    expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    expect(journal_kinds.call).to eq(%w[deal roles nominate])
  end

  it "keeps unsent events through a reload with no doubles" do
    cut_connection.call
    press_keys("n", "5")
    expect(page).to have_css(".lp-status--bad")
    visit live_judge_protocol_path(game)
    expect_controller_connected("#live-protocol[data-live-protocol-connected]")
    expect(page).to have_css(".lp-chip", count: 1, text: "5")
    expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    expect(journal_kinds.call).to eq(%w[deal roles nominate])
  end

  it "does not ask the server to delete what it never received" do
    cut_connection.call
    press_keys("n", "5", :space)
    expect(page).to have_css(".lp-seat--speaking", text: "2")
    press_keys([ :control, "z" ])
    expect(page).to have_css(".lp-seat--speaking", text: "1")
    restore_connection.call
    expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    expect(journal_kinds.call).to eq(%w[deal roles nominate])
  end

  it "undoes on the server and returns the roles" do
    press_keys([ :control, "z" ])
    expect(page).to have_text(I18n.t("live_protocols.screen.roles.title"))
    press_keys([ :control, "z" ])
    expect(page).to have_text(I18n.t("live_protocols.screen.deal.title"))
    expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    expect([ journal_kinds.call, seats.first.reload.role_code ]).to eq([ [], nil ])
  end

  it "stops and says so when the server refuses" do
    page.execute_script("window.fetch = () => Promise.resolve(new Response('{}', { status: 422 }))")
    press_keys("n", "5")
    expect(page).to have_css(".lp-status--bad", text: I18n.t("live_protocols.screen.connection.rejected"))
  end

  context "when the game is finished and its result reset elsewhere while the finish of this page is unsent" do
    before do
      cut_connection.call
      press_keys([ :shift, "d" ])
      expect(page).to have_css(".lp-status--bad", text: I18n.t("live_protocols.screen.connection.offline"))
      game.update!(result: "peace_victory")
      game.update!(result: "in_progress")
    end

    it "does not finish the game again once the connection is back" do
      restore_connection.call
      expect(page).to have_css(".lp-flash", exact_text: I18n.t("live_protocols.screen.errors.finish_outdated"), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-seat--speaking", text: "1")
      expect([ game.reload.result, journal_kinds.call ]).to eq([ "in_progress", %w[deal roles] ])
    end

    it "does not finish the game again after a reload, and lets the judge finish it" do
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-connected]")
      expect(page).to have_css(".lp-flash", exact_text: I18n.t("live_protocols.screen.errors.finish_outdated"))
      expect([ game.reload.result, journal_kinds.call ]).to eq([ "in_progress", %w[deal roles] ])

      press_keys([ :shift, "d" ])
      expect(page).to have_current_path(edit_judge_protocol_path(game), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(game.reload.result).to eq("draw")
    end
  end

  # The page was opened on a finished game: a copy of it kept by Turbo would still say so after the reset.
  context "when the judge leaves a game reopened on the page with its new finish unsent, and comes back" do
    let(:queued_kinds) { -> { JSON.parse(page.evaluate_script("localStorage.getItem('live_protocol_queue_#{game.id}')")).flat_map { |item| item["events"].pluck("kind") } } }
    let(:refuse_writes) do
      lambda do
        page.execute_script(<<~JS)
          const fetch = window.fetch
          window.fetch = (url, options = {}) => String(url).endsWith("/live/events") ? Promise.resolve(new Response("{}", { status: 422 })) : fetch(url, options)
        JS
      end
    end

    before do
      game.update!(result: "draw")
      visit live_judge_protocol_path(game)
      expect_controller_connected("#live-protocol[data-live-protocol-subscribed]")
      game.update!(result: "in_progress")
      LiveProtocolChannel.journal_changed(game)
      expect(page).to have_css("#lp-work .lp-act", wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      refuse_writes.call
      press_keys([ :shift, "d" ])
      expect(page).to have_css(".lp-status--bad", exact_text: I18n.t("live_protocols.screen.connection.rejected"))
    end

    it "keeps the finish" do
      click_link I18n.t("live_protocols.edit_link")
      expect_controller_connected("[data-protocol-autosave-connected]")
      page.go_back
      expect_controller_connected("#live-protocol[data-live-protocol-connected]")
      expect(page).to have_css(".lp-log", text: I18n.t("live_protocols.screen.log.kind_game_finished"))
      expect(queued_kinds.call).to eq(%w[game_finished])
    end
  end

  context "when the game is finished elsewhere before the actions are sent" do
    let(:finished_text) { I18n.t("live_protocols.screen.connection.rejected_finished") }
    let(:reopen) do
      lambda do
        visit live_judge_protocol_path(game)
        expect_controller_connected("#live-protocol[data-live-protocol-connected]")
      end
    end

    before do
      cut_connection.call
      press_keys("n", "5")
      expect(page).to have_css(".lp-status--bad")
      game.update!(result: "draw")
      reopen.call
    end

    it "lets the judge delete the refused actions for good, after a question" do
      click_button I18n.t("live_protocols.screen.writer.discard"), wait: StimulusHelpers::SERVER_ANSWER_WAIT
      within("[role='dialog']", text: I18n.t("live_protocols.screen.writer.discard_text_one", count: 1)) do
        expect(page).to have_button(I18n.t("live_protocols.screen.writer.cancel"), focused: true)
      end
      press_keys(:escape)
      expect(page).to have_no_css("[role='dialog']")
      expect(page).to have_button(I18n.t("live_protocols.screen.writer.discard"), focused: true)

      press_keys(:return, :tab, :return)
      expect(page).to have_css(".lp-status", exact_text: saved_text)
      expect(page).to have_css(".lp-log .lp-entry", count: 2)
      expect(page).to have_current_path(live_judge_protocol_path(game))

      game.update!(result: "in_progress")
      reopen.call
      expect(page).to have_css("#live-protocol[data-live-protocol-subscribed] #lp-work .lp-act", wait: StimulusHelpers::CONNECT_WAIT)
      expect(page).to have_css(".lp-status", exact_text: saved_text)
      expect(journal_kinds.call).to eq(%w[deal roles])
    end

    it "says the game is finished and sends the actions once the result is reset" do
      expect(page).to have_css(".lp-status--bad", exact_text: finished_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(journal_kinds.call).to eq(%w[deal roles])

      game.update!(result: "in_progress")
      reopen.call
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(journal_kinds.call).to eq(%w[deal roles nominate])
    end
  end

  context "when the finish of the game is undone with the connection lost" do
    let(:lose_answer) do
      lambda do
        page.execute_script(<<~JS)
          window.realFetch = window.fetch
          window.fetch = (url, options) => window.realFetch(url, options).then(() => { throw new TypeError("offline") })
        JS
      end
    end
    let(:finish_and_undo) do
      lambda do
        press_keys([ :shift, "d" ])
        expect(page).to have_css(".lp-status--bad", text: I18n.t("live_protocols.screen.connection.offline"), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        press_keys([ :control, "z" ])
        expect(page).to have_css(".lp-seat--speaking", text: "1")
        restore_connection.call
      end
    end

    it "does not finish the game when the finish never reached the server" do
      cut_connection.call
      finish_and_undo.call
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect([ game.reload.result, journal_kinds.call ]).to eq([ "in_progress", %w[deal roles] ])
    end

    it "says the game is finished when only the answer was lost" do
      lose_answer.call
      finish_and_undo.call
      expect(page).to have_css(".lp-writer", text: I18n.t("live_protocols.screen.writer.take_over_finished"), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
      expect(page).to have_css(".lp-log", text: I18n.t("live_protocols.screen.log.kind_game_finished"))
      expect([ game.reload.result, journal_kinds.call ]).to eq([ "draw", %w[deal roles game_finished] ])
    end

    context "when the finish was refused since" do
      let(:lose_answer_then_refuse) do
        lambda do
          page.execute_script(<<~JS)
            window.realFetch = window.fetch
            let sent = false
            window.fetch = (url, options) => {
              if (sent) return Promise.resolve(new Response("{}", { status: 401 }))
              sent = true
              return window.realFetch(url, options).then(() => { throw new TypeError("offline") })
            }
          JS
        end
      end

      it "says the game is finished" do
        lose_answer_then_refuse.call
        press_keys([ :shift, "d" ])
        expect(page).to have_css(".lp-status--bad", text: I18n.t("live_protocols.screen.connection.rejected"), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        restore_connection.call
        press_keys([ :control, "z" ])
        expect(page).to have_css(".lp-writer", text: I18n.t("live_protocols.screen.writer.take_over_finished"), wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect([ game.reload.result, journal_kinds.call ]).to eq([ "draw", %w[deal roles game_finished] ])
      end
    end
  end

  context "when the result of a finished game is reset" do
    let(:reopen) do
      lambda do
        visit live_judge_protocol_path(game)
        expect_controller_connected("#live-protocol[data-live-protocol-connected]")
      end
    end
    let(:stored_queue) { -> { JSON.parse(page.evaluate_script("localStorage.getItem('live_protocol_queue_#{game.id}')")) } }
    let(:queue_undo_of_finish) do
      lambda do
        item = { type: "delete", actionId: "end", finish: true }
        page.execute_script("localStorage.setItem('live_protocol_queue_#{game.id}', arguments[0])", [ item ].to_json)
      end
    end

    before do
      create(:game_protocol_event, game:, action_id: "end", position: 3, kind: "game_finished", metadata: { "result" => "draw" })
      queue_undo_of_finish.call if undo_queued
      reopen.call
    end

    context "with nothing unsent" do
      let(:undo_queued) { false }

      it "goes on from where the game stopped" do
        expect(page).to have_css(".lp-seat--speaking", text: "1")
        press_keys("n", "5")
        expect(page).to have_css(".lp-chip", text: "5")
        press_keys(:space, [ :control, "z" ])
        expect(page).to have_css(".lp-seat--speaking", text: "1")
        expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect([ game.reload.result, journal_kinds.call ]).to eq([ "in_progress", %w[deal roles nominate] ])
      end
    end

    context "with the undo of the finish stuck in the queue" do
      let(:undo_queued) { true }

      it "sends the undo and what the judge does next" do
        expect(page).to have_css(".lp-seat--speaking", text: "1")
        press_keys("n", "5")
        expect(page).to have_css(".lp-chip", text: "5")
        expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
        expect([ stored_queue.call, journal_kinds.call ]).to eq([ [], %w[deal roles nominate] ])
      end
    end
  end

  context "when the only action behind a claim is undone and the game is finished elsewhere" do
    let(:reopen) do
      lambda do
        visit live_judge_protocol_path(game)
        expect_controller_connected("#live-protocol[data-live-protocol-connected]")
      end
    end
    let(:stored_queue) { -> { JSON.parse(page.evaluate_script("localStorage.getItem('live_protocol_queue_#{game.id}')")) } }

    before do
      game.game_writer.update!(web_id: "another-browser", released_at: Time.current)
      reopen.call
      cut_connection.call
      press_keys("n", "5")
      expect(page).to have_css(".lp-status--bad")
      press_keys([ :control, "z" ])
      expect(page).to have_no_css(".lp-chip")
      game.update!(result: "draw")
    end

    it "has nothing to send and shows no refusal after a reload" do
      expect(stored_queue.call).to eq([])

      reopen.call
      expect(page).to have_css(".lp-status", exact_text: saved_text, wait: StimulusHelpers::SERVER_ANSWER_WAIT)
    end
  end
end
