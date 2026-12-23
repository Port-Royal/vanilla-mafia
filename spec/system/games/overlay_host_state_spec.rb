require "rails_helper"

# The phase and timer plate in the middle of the overlay header, from the host state MafHost reports. The test cable
# adapter never reaches the browser, so the specs hand a broadcast payload straight to the overlay controller, exactly
# as GameProtocolChannel would deliver it.
RSpec.describe "Game overlay host state" do
  let_it_be(:competition) { create(:competition, name: "Зимний кубок 2026") }
  let_it_be(:game) { create(:game, competition:, game_number: 3, games_total: 10, table_number: 1, judge: "Mr. Wolf") }
  let(:timer) { { "mode" => "speech", "remaining_ms" => 42_000, "total_ms" => 60_000, "running" => true } }
  let(:age) { 0.seconds }
  let(:settings) { {} }
  let(:payloads) { [] }
  let!(:started_at) { monotonic_now }
  let(:controller_js) do
    'window.Stimulus.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")'
  end
  let(:speaker) do
    page.evaluate_script(<<~JS)
      (() => {
        const tile = document.getElementById("seat-7")
        return { ring: getComputedStyle(tile).boxShadow, bar: getComputedStyle(tile.querySelector(".overlay-bottom")).backgroundColor }
      })()
    JS
  end

  before do
    create(:game_host_state, game:, phase: "day", timer:, speaker_seat: 7, sent_at: Time.current, received_at: Time.current - age)
    game.update!(settings)
    visit overlay_game_path(game)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "overlay controller is not connected" unless page.evaluate_script("!!#{controller_js}")
    end
    page.execute_script("arguments[0].forEach((payload) => #{controller_js}.handleUpdate(payload))", payloads)
  end

  context "with a running speech timer" do
    # The clock counts down in real time from when the state was received, so it may show any second between 42 and
    # what is left after all the time since the state was created; the hash reads the clock before the time it took.
    let(:reading) { { clock: plate["clock"], elapsed: monotonic_now - started_at } }
    let(:clocks_since_start) { (42 - reading[:elapsed].ceil..42).map { |seconds| format("%d:%02d", seconds / 60, seconds % 60) } }

    it "shows the phase and the mode in capitals with the time left", :aggregate_failures do
      expect(plate["label"]).to eq("ДЕНЬ · РЕЧЬ")
      expect(reading[:clock]).to be_in(clocks_since_start)
    end

    it "centres the plate in the header, level with the info block" do
      expect([ plate["centre"], plate["top"] ]).to match([ be_within(1).of(plate["viewport"] / 2.0), be_within(1).of(plate["infoTop"]) ])
    end

    it "ticks the clock down locally" do
      first = plate["clock"]
      page.document.synchronize(5) { raise Capybara::ExpectationNotMet, "the clock did not tick" if plate["clock"] == first }

      expect(plate["clock"]).not_to eq(first)
    end

    it "rings the speaker's tile in gold" do
      expect(speaker).to match("ring" => include("rgb(243, 201, 79)"), "bar" => "rgb(243, 201, 79)")
    end
  end

  context "with ten seconds left" do
    let(:timer) { { "mode" => "speech", "remaining_ms" => 10_000, "total_ms" => 60_000, "running" => false } }

    it "turns the digits red and dims them while stopped" do
      expect(plate.values_at("clock", "clockColour", "clockOpacity")).to eq([ "0:10", "rgb(255, 138, 115)", "0.6" ])
    end
  end

  context "when the last state is older than ninety seconds" do
    let(:age) { 91.seconds }

    it "hides the plate and the speaker's ring", :aggregate_failures do
      expect(plate["shown"]).to be(false)
      expect(speaker["ring"]).to eq("none")
    end
  end

  context "when the judge hides the phase and the timer" do
    let(:payloads) { [ { scope: "game", field: "hide_host_state", value: "1" } ] }

    it "hides the plate and the speaker's ring", :aggregate_failures do
      expect(plate["shown"]).to be(false)
      expect(speaker["ring"]).to eq("none")
    end
  end

  context "when the setting is on from the start and turned off" do
    let(:settings) { { hide_host_state: true } }
    let(:payloads) { [ { scope: "game", field: "hide_host_state", value: "0" } ] }

    it "shows the plate again" do
      expect(plate["shown"]).to be(true)
    end
  end

  context "when the game finishes" do
    let(:payloads) { [ { scope: "phase", phase: "finished" } ] }

    it "hides the plate" do
      expect(plate["shown"]).to be(false)
    end
  end

  context "without a timer" do
    let(:timer) { nil }

    it "shows the phase alone" do
      expect(plate.values_at("shown", "label")).to eq([ true, "ДЕНЬ" ])
    end
  end

  def monotonic_now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def plate
    page.evaluate_script(<<~JS)
      (() => {
        const plate = document.getElementById("overlay-host-state")
        const rect = plate.getBoundingClientRect()
        const clock = document.querySelector(".overlay-host-state-clock")
        return {
          shown: plate.getClientRects().length > 0,
          label: document.querySelector(".overlay-host-state-label").innerText,
          clock: clock.textContent,
          clockColour: getComputedStyle(clock).color,
          clockOpacity: getComputedStyle(clock).opacity,
          centre: rect.left + rect.width / 2,
          viewport: window.innerWidth,
          top: rect.top,
          infoTop: document.getElementById("overlay-info").getBoundingClientRect().top
        }
      })()
    JS
  end
end
