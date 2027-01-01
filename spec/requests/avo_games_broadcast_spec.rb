# frozen_string_literal: true

require "rails_helper"

# The protocol form and the admin both change a game's result, so the overlay and the live protocol pages hear the same.
RSpec.describe "Avo game broadcasts" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:role_peace) { create(:role, code: "peace", name: "Мирный") }

  let(:game) { create(:game, hide_roles:, result: initial_result) }
  let(:hide_roles) { false }
  let(:initial_result) { "in_progress" }
  let(:sent) { [] }
  let(:phase_finished) { [ GameProtocolChannel, game, { scope: "phase", phase: "finished" } ] }
  let(:phase_deal) { [ GameProtocolChannel, game, { scope: "phase", phase: "deal" } ] }
  let(:journal_signal) { [ LiveProtocolChannel, game, hash_including(scope: "journal") ] }
  let(:save_game) { ->(attrs) { patch "/avo/resources/games/#{game.slug}", params: { game: attrs } } }

  before do
    sign_in admin
    create(:game_participation, game:, seat: 3, role_code: "peace")
    create(:game_protocol_event, game:, position: 1, kind: "deal", phase: "deal", day_number: 0)
    [ GameProtocolChannel, LiveProtocolChannel ].each do |channel|
      allow(channel).to receive(:broadcast_to) { |target, payload| sent << [ channel, target, payload ] }
    end
  end

  context "when the admin finishes a running game" do
    before { save_game.call(result: "draw") }

    it "saves the result" do
      expect(game.reload.result).to eq("draw")
    end

    it "returns to the admin's game page" do
      expect(response).to redirect_to("/avo/resources/games/#{game.slug}")
    end

    it "sends the finished phase and the journal signal, once each" do
      expect(sent).to match([ phase_finished, journal_signal ])
    end
  end

  context "when the admin finishes a running game with hidden roles" do
    let(:hide_roles) { true }

    before { save_game.call(result: "peace_victory") }

    it "also reveals the roles" do
      expect(sent).to match([
        phase_finished,
        journal_signal,
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "0" } ],
        [ GameProtocolChannel, game, { scope: "participation", seat: 3, field: "role_code", value: "peace" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ])
    end
  end

  context "when the admin sets a finished game back in progress" do
    let(:initial_result) { "draw" }

    before { save_game.call(result: "in_progress") }

    it "sends the phase replayed from the journal and the journal signal" do
      expect(sent).to match([ phase_deal, journal_signal ])
    end
  end

  context "when the admin sets a finished game with hidden roles back in progress" do
    let(:initial_result) { "draw" }
    let(:hide_roles) { true }

    before { save_game.call(result: "in_progress") }

    it "also hides the roles again" do
      expect(sent).to match([
        phase_deal,
        journal_signal,
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "1" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ])
    end
  end

  context "when the admin corrects the result of a finished game" do
    let(:initial_result) { "draw" }

    before { save_game.call(result: "mafia_victory") }

    it "saves the result" do
      expect(game.reload.result).to eq("mafia_victory")
    end

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the admin edits another field of a running game" do
    let(:hide_roles) { true }

    before { save_game.call(name: "Финал", result: "in_progress") }

    it "saves the field" do
      expect(game.reload.name).to eq("Финал")
    end

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the admin edits the fields of the overlay's info block" do
    let(:game) { create(:game, game_number: 2, games_total: nil, judge: "Старый судья") }

    context "with every field changed" do
      let(:stage) { create(:competition, name: "Финал серии") }

      before { save_game.call(game_number: "3", games_total: "8", judge: "Новый судья", competition_id: stage.id) }

      it "sends each in the format of the protocol form" do
        expect(sent).to contain_exactly(
          [ GameProtocolChannel, game, { scope: "game", field: "game_number", value: "3" } ],
          [ GameProtocolChannel, game, { scope: "game", field: "games_total", value: "8" } ],
          [ GameProtocolChannel, game, { scope: "game", field: "judge", value: "Новый судья" } ],
          [ GameProtocolChannel, game, { scope: "game", field: "competition", value: "Финал серии" } ]
        )
      end
    end

    context "with one field changed and the others posted as they were" do
      before { save_game.call(game_number: "2", games_total: "", judge: "Новый судья", competition_id: game.competition_id) }

      it "sends the changed field only" do
        expect(sent).to eq([ [ GameProtocolChannel, game, { scope: "game", field: "judge", value: "Новый судья" } ] ])
      end
    end

    context "with the optional fields cleared" do
      let(:game) { create(:game, game_number: 2, games_total: 8, judge: "Старый судья") }

      before { save_game.call(games_total: "", judge: "") }

      it "sends blanks" do
        expect(sent).to contain_exactly(
          [ GameProtocolChannel, game, { scope: "game", field: "games_total", value: "" } ],
          [ GameProtocolChannel, game, { scope: "game", field: "judge", value: "" } ]
        )
      end
    end

    context "with a value the game refuses" do
      before { save_game.call(judge: "Новый судья", games_total: "1") }

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end

    context "when a judge saves a newer value right after the admin's save" do
      before do
        allow(BroadcastGameStateService).to receive(:call) { Game.where(id: game.id).update_all(judge: "Судья с формы") }
        save_game.call(judge: "Новый судья")
      end

      it "sends the stored value" do
        expect(sent).to eq([ [ GameProtocolChannel, game, { scope: "game", field: "judge", value: "Судья с формы" } ] ])
      end
    end
  end

  context "when the admin attaches the game on another competition's page" do
    let(:stage) { create(:competition, name: "Финал серии") }

    before { post "/avo/resources/competitions/#{stage.slug}/games", params: { fields: { related_id: game.id } } }

    it "moves the game" do
      expect(game.reload.competition).to eq(stage)
    end

    it "sends the competition's name" do
      expect(sent).to eq([ [ GameProtocolChannel, game, { scope: "game", field: "competition", value: "Финал серии" } ] ])
    end
  end

  # Avo saves only what the admin changed, so the judge's setting stays; the roles must not go out over it.
  context "when a judge hides the roles while the admin's save is on its way" do
    let(:hide_signal) do
      [
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "1" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ]
    end

    before do
      allow_any_instance_of(Avo::Resources::Game).to receive(:find_record).and_wrap_original do |find, *args, **options|
        find.call(*args, **options).tap { Game.where(id: game.id).update_all(hide_roles: true) }
      end
      save_game.call(attrs)
    end

    context "when the admin changes another field" do
      let(:attrs) { { name: "Финал" } }

      it "saves the field and keeps the judge's setting" do
        expect(game.reload).to have_attributes(name: "Финал", hide_roles: true)
      end

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end

    context "when the admin sets a finished game back in progress" do
      let(:initial_result) { "draw" }
      let(:attrs) { { result: "in_progress" } }

      it "hides the roles" do
        expect(sent).to match([ phase_deal, journal_signal, *hide_signal ])
      end

      it "returns to the admin's game page" do
        expect(response).to redirect_to("/avo/resources/games/#{game.slug}")
      end
    end
  end

  context "when a judge sets a finished game back in progress while the admin corrects its result" do
    let(:initial_result) { "draw" }
    let(:hide_roles) { true }

    before do
      allow_any_instance_of(Avo::Resources::Game).to receive(:find_record).and_wrap_original do |find, *args, **options|
        find.call(*args, **options).tap { Game.where(id: game.id).update_all(result: "in_progress") }
      end
      save_game.call(result: "mafia_victory")
    end

    it "sends the finished phase, the journal signal and the roles" do
      expect(sent).to match([
        phase_finished,
        journal_signal,
        [ GameProtocolChannel, game, { scope: "game", field: "hide_roles", value: "0" } ],
        [ GameProtocolChannel, game, { scope: "participation", seat: 3, field: "role_code", value: "peace" } ],
        [ GameProtocolChannel, game, { scope: "checks", checks: [] } ]
      ])
    end
  end

  context "when the save fails validation" do
    let(:hide_roles) { true }

    before { save_game.call(result: "draw", game_number: "") }

    it "shows the form again" do
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "keeps the game in progress" do
      expect(game.reload).to be_in_progress
    end

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end
end
