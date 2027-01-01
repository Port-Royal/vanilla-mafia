require "rails_helper"

# The protocol form shows the seats and the players only for a game to be kept live, and the full table once a
# result is chosen (protocol_layout_controller.js). Tab goes down the player column (player_column_controller.js).
RSpec.describe "Protocol form layout" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:players) { %w[Акула Барсук Волк].map { |name| create(:player, name:) } }
  let_it_be(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }

  # The table header is set in capitals.
  let(:role_header) { /\A#{GameParticipation.human_attribute_name(:role_code)}\z/i }
  let(:draw) { I18n.t("activerecord.attributes.game.results.draw") }
  let(:in_progress) { I18n.t("activerecord.attributes.game.results.in_progress") }

  def player_field(seat) = find_field("participations[#{seat}][player_name]")

  def focused_name = page.evaluate_script("document.activeElement.name")

  before { sign_in judge }

  describe "switching between a game kept live and a finished one" do
    before do
      visit new_judge_protocol_path
      expect_controllers_connected
      player_field(1).fill_in(with: "Волк")
    end

    it "starts with the seats and the players only" do
      expect(page).to have_no_css("th", text: role_header)
    end

    context "when a result is chosen" do
      before { choose draw }

      it "shows the full table" do
        expect(page).to have_css("th", text: role_header).and have_field("participations[1][role_code]")
      end

      it "keeps the typed player" do
        expect(page).to have_field("participations[1][player_name]", with: "Волк")
      end
    end

    context "when the game goes back in progress" do
      before do
        choose draw
        find_field("participations[1][notes]").fill_in(with: "Заметка")
        choose in_progress
      end

      it "hides the result columns again" do
        expect(page).to have_no_field("participations[1][notes]")
      end

      it "keeps the typed notes for when a result is chosen" do
        choose draw
        expect(page).to have_field("participations[1][notes]", with: "Заметка")
      end
    end
  end

  describe "Tab in the player column" do
    before do
      visit new_judge_protocol_path
      expect_controllers_connected
    end

    context "with a game kept live" do
      before { player_field(1).send_keys(:tab) }

      it "moves to the next seat's player" do
        expect(focused_name).to eq("participations[2][player_name]")
      end
    end

    context "with a finished game while the names are entered" do
      before do
        choose draw
        player_field(4).fill_in(with: "Волк")
        player_field(4).send_keys(:escape, :tab)
      end

      it "moves to the next seat's empty player, not to the role" do
        expect(focused_name).to eq("participations[5][player_name]")
      end
    end

    # Once the names are in, the results are entered across each row.
    context "with a finished game whose names are entered" do
      before do
        choose draw
        player_field(4).fill_in(with: "Волк")
        player_field(5).fill_in(with: "Акула")
        player_field(4).send_keys(:escape, :tab)
      end

      it "moves to the seat's role" do
        expect(focused_name).to eq("participations[4][role_code]")
      end
    end

    context "with Shift+Tab" do
      before { player_field(4).send_keys(%i[shift tab]) }

      it "moves to the previous seat's player" do
        expect(focused_name).to eq("participations[3][player_name]")
      end
    end

    context "with a washed suggestion" do
      before { player_field(1).send_keys(:arrow_down, :arrow_down, :tab) }

      it "takes the suggestion" do
        expect(page).to have_field("participations[1][player_name]", with: "Барсук")
      end

      it "moves to the next seat's player" do
        expect(focused_name).to eq("participations[2][player_name]")
      end
    end

    context "with the last seat" do
      before { player_field(10).send_keys(:tab) }

      it "moves on past the table" do
        expect(page.evaluate_script("document.activeElement.type")).to eq("submit")
      end
    end
  end

  # One first killed per game: marking a seat moves the mark there, on the page and in the saved protocol.
  describe "the first killed of a finished game" do
    let_it_be(:game) { create(:game, result: "draw") }
    let_it_be(:killed) { create(:game_participation, game:, player: players[0], seat: 1, first_shoot: true) }
    let_it_be(:other) { create(:game_participation, game:, player: players[1], seat: 2) }

    def stored_marks
      page.document.synchronize(StimulusHelpers::SERVER_ANSWER_WAIT) do
        marks = [ killed.reload.first_shoot, other.reload.first_shoot ]
        raise Capybara::ExpectationNotMet, "mark not moved yet: #{marks.inspect}" unless marks == [ false, true ]

        marks
      end
    end

    before do
      visit edit_judge_protocol_path(game)
      expect_controllers_connected
      click_button I18n.t("game_protocols.autosave.toggle_off")
      find("input[type='checkbox'][name='participations[2][first_shoot]']").click
    end

    it "takes the mark off the other seat" do
      expect(page).to have_no_checked_field("participations[1][first_shoot]", type: "checkbox")
    end

    it "saves the moved mark" do
      expect(stored_marks).to eq([ false, true ])
    end
  end
end
