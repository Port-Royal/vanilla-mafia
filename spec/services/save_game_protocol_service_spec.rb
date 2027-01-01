require "rails_helper"

RSpec.describe SaveGameProtocolService do
  describe ".call" do
    let_it_be(:role_don) { create(:role, code: "don", name: "Дон") }
    let_it_be(:role_maf) { create(:role, code: "maf", name: "Мафия") }
    let_it_be(:existing_player) { create(:player, name: "Алексей") }
    let_it_be(:competition) { create(:competition, :series) }

    let(:game) { Game.new }
    let(:game_params) do
      { game_number: 1, played_on: "2026-01-15", name: "Тестовая", result: "peace_victory", judge: "Иван", competition_id: competition.id }
    end

    context "when creating a new game with participations" do
      let(:participations_params) do
        params = {}
        params["1"] = { player_name: "Алексей", role_code: "don", plus: "1", minus: "0", best_move: "0.5", first_shoot: "0", notes: "Капитан" }
        params["2"] = { player_name: "Новый Игрок", role_code: "maf", plus: "0", minus: "1", best_move: "", first_shoot: "1", notes: "", best_move_seats: [ "1", "", "5" ] }
        (3..10).each { |i| params[i.to_s] = { player_name: "", role_code: "", plus: "", minus: "", best_move: "", first_shoot: "0", notes: "" } }
        ActionController::Parameters.new(params).permit!
      end

      it "returns a successful result" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        expect(result.success).to be true
      end

      it "returns no errors" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        expect(result.errors).to eq([])
      end

      it "creates the game" do
        expect {
          described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        }.to change(Game, :count).by(1)
      end

      it "sets game attributes correctly" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        expect(result.game).to have_attributes(game_number: 1, judge: "Иван")
      end

      it "creates participations for filled seats" do
        expect {
          described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        }.to change(GameParticipation, :count).by(2)
      end

      it "assigns the existing player by name" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        participation = result.game.game_participations.find_by(seat: 1)
        expect(participation.player).to eq(existing_player)
      end

      it "creates a new player when not found" do
        expect {
          described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        }.to change(Player, :count).by(1)
      end

      it "sets role_code on participation" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        participation = result.game.game_participations.find_by(seat: 1)
        expect(participation.role_code).to eq("don")
      end

      it "sets numeric fields on participation" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        participation = result.game.game_participations.find_by(seat: 1)
        expect(participation).to have_attributes(plus: 1, minus: 0, best_move: 0.5)
      end

      it "sets notes on participation" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        participation = result.game.game_participations.find_by(seat: 1)
        expect(participation.notes).to eq("Капитан")
      end

      # A game typed in from paper has no live journal to mark the first killed.
      it "marks the submitted first killed" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        expect(result.game.game_participations.order(:seat).pluck(:first_shoot)).to eq([ false, true ])
      end

      it "stores blank notes as nil and keeps submitted minus" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        expect(result.game.game_participations.find_by(seat: 2)).to have_attributes(notes: nil, minus: 1)
      end

      # The live protocol writes the best move seats, so a submitted value is not taken.
      it "ignores submitted best move seats" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        expect(result.game.game_participations.find_by(seat: 2).best_move_seats).to be_nil
      end

      it "skips seats with blank player_name" do
        result = described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        expect(result.game.game_participations.count).to eq(2)
      end
    end

    context "when game params are invalid" do
      let(:invalid_game_params) { { game_number: nil, competition_id: competition.id } }
      let(:participations_params) do
        params = {}
        (1..10).each { |i| params[i.to_s] = { player_name: "", role_code: "" } }
        ActionController::Parameters.new(params).permit!
      end

      it "returns a failure result" do
        result = described_class.call(game: game, game_params: invalid_game_params, participations_params: participations_params)
        expect(result.success).to be false
      end

      it "does not create a game" do
        expect {
          described_class.call(game: game, game_params: invalid_game_params, participations_params: participations_params)
        }.not_to change(Game, :count)
      end

      it "includes error messages" do
        result = described_class.call(game: game, game_params: invalid_game_params, participations_params: participations_params)
        expect(result.errors).to match([ a_string_including("Номер игры не может быть пустым") ])
      end

      it "returns the game" do
        result = described_class.call(game: game, game_params: invalid_game_params, participations_params: participations_params)
        expect(result.game).to be(game)
      end
    end

    context "when updating an existing game" do
      let!(:game_to_update) { create(:game, game_number: 2, judge: "Старый") }
      let!(:old_participation) { create(:game_participation, game: game_to_update, player: existing_player, seat: 1) }
      let(:update_game_params) { { game_number: 2, judge: "Новый" } }
      let(:participations_params) do
        params = {}
        params["1"] = { player_name: "Алексей", role_code: "don", plus: "2", minus: "1", best_move: "0.25", first_shoot: "0", notes: "Новое" }
        (2..10).each { |i| params[i.to_s] = { player_name: "", role_code: "" } }
        ActionController::Parameters.new(params).permit!
      end

      it "updates game attributes" do
        result = described_class.call(game: game_to_update, game_params: update_game_params, participations_params: participations_params)
        expect(result.game.reload.judge).to eq("Новый")
      end

      it "updates existing participation" do
        described_class.call(game: game_to_update, game_params: update_game_params, participations_params: participations_params)
        expect(old_participation.reload).to have_attributes(role_code: "don", plus: 2, minus: 1, best_move: 0.25, notes: "Новое")
      end

      context "when the participation has a first shoot and best move seats from the live protocol" do
        before do
          create(:game_protocol_event, game: game_to_update)
          old_participation.update!(first_shoot: true, best_move_seats: [ 3, 7 ])
          described_class.call(game: game_to_update, game_params: update_game_params, participations_params: participations_params)
        end

        it "keeps them" do
          expect(old_participation.reload).to have_attributes(first_shoot: true, best_move_seats: [ 3, 7 ])
        end
      end

      context "when the participation was marked first killed by the form" do
        before do
          old_participation.update!(first_shoot: true)
          described_class.call(game: game_to_update, game_params: update_game_params, participations_params: participations_params)
        end

        it "takes the unmarked box" do
          expect(old_participation.reload.first_shoot).to be false
        end
      end

      context "when the first killed is posted blank" do
        let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Алексей", first_shoot: "" }).permit! }

        before do
          old_participation.update!(first_shoot: true)
          described_class.call(game: game_to_update, game_params: update_game_params, participations_params: participations_params)
        end

        it "unmarks it rather than leaving it unknown" do
          expect(old_participation.reload.first_shoot).to be(false)
        end
      end

      # A game kept live posts the seat and the player only: the rest is entered after the game.
      context "when the form posts only the players" do
        let(:participations_params) do
          ActionController::Parameters.new((1..10).to_h { |seat| [ seat.to_s, { player_name: seat == 1 ? "Алексей" : "" } ] }).permit!
        end

        before do
          old_participation.update!(role_code: "don", plus: 2, minus: 1, best_move: 0.5, notes: "Было", status: "voted_out", first_shoot: true)
          described_class.call(game: game_to_update, game_params: update_game_params, participations_params: participations_params)
        end

        it "keeps the stored results" do
          expect(old_participation.reload).to have_attributes(
            role_code: "don", plus: 2, minus: 1, best_move: 0.5, notes: "Было", status: "voted_out", first_shoot: true
          )
        end
      end

      it "persists status when provided" do
        params = { "1" => { player_name: "Алексей", role_code: "don", plus: "2", minus: "0", best_move: "", first_shoot: "0", notes: "", status: "voted_out" } }
        (2..10).each { |i| params[i.to_s] = { player_name: "", role_code: "" } }
        described_class.call(
          game: game_to_update,
          game_params: update_game_params,
          participations_params: ActionController::Parameters.new(params).permit!
        )
        expect(old_participation.reload.status).to eq("voted_out")
      end

      it "ignores an invalid status value without raising" do
        params = { "1" => { player_name: "Алексей", role_code: "don", plus: "2", minus: "0", best_move: "", first_shoot: "0", notes: "", status: "vaporized" } }
        (2..10).each { |i| params[i.to_s] = { player_name: "", role_code: "" } }
        expect {
          described_class.call(
            game: game_to_update,
            game_params: update_game_params,
            participations_params: ActionController::Parameters.new(params).permit!
          )
        }.not_to raise_error
        expect(old_participation.reload.status).to eq("alive")
      end
    end

    context "when clearing a previously filled seat" do
      let!(:game_to_update) { create(:game, game_number: 3) }
      let!(:participation_to_remove) { create(:game_participation, game: game_to_update, player: existing_player, seat: 1) }
      let(:participations_params) do
        params = {}
        (1..10).each { |i| params[i.to_s] = { player_name: "", role_code: "" } }
        ActionController::Parameters.new(params).permit!
      end

      it "removes the participation" do
        expect {
          described_class.call(game: game_to_update, game_params: { game_number: 3 }, participations_params: participations_params)
        }.to change(GameParticipation, :count).by(-1)
      end
    end

    context "when game has legacy participations without seats" do
      let_it_be(:other_player) { create(:player, name: "Борис") }
      let!(:game_to_update) { create(:game, game_number: 4) }
      let!(:legacy_participation) { create(:game_participation, game: game_to_update, player: existing_player, seat: nil) }
      let(:participations_params) do
        params = {}
        params["1"] = { player_name: "Алексей", role_code: "don", plus: "1", minus: "0", best_move: "", first_shoot: "0", notes: "" }
        (2..10).each { |i| params[i.to_s] = { player_name: "", role_code: "" } }
        ActionController::Parameters.new(params).permit!
      end

      it "assigns a seat to the legacy participation" do
        described_class.call(game: game_to_update, game_params: { game_number: 4 }, participations_params: participations_params)
        expect(legacy_participation.reload.seat).to eq(1)
      end

      it "does not create a duplicate participation" do
        expect {
          described_class.call(game: game_to_update, game_params: { game_number: 4 }, participations_params: participations_params)
        }.not_to change(GameParticipation, :count)
      end
    end

    context "when a participation fails validation after the game is saved" do
      let(:participations_params) do
        ActionController::Parameters.new("1" => { player_name: "Алексей", minus: "-1" }).permit!
      end
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }

      it "rolls back the game" do
        expect { result }.not_to change(Game, :count)
      end

      it "returns a failure with the validation message" do
        expect(result).to have_attributes(
          success: false,
          game: game,
          errors: [ a_string_including("Минус может иметь значение большее или равное 0") ]
        )
      end
    end

    # The players are created seat by seat, before their participations are saved: a failed submit must take back
    # the players it created, or they stay in the list with no game.
    context "when a later seat fails after a new player is seated" do
      let(:participations_params) do
        ActionController::Parameters.new(
          "1" => { player_name: "Новичок Первый" },
          "2" => { player_name: "Новичок Второй", minus: "-1" }
        ).permit!
      end
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }

      it "fails" do
        expect(result.success).to be false
      end

      it "leaves no new player behind" do
        expect { result }.not_to change(Player, :count)
      end
    end

    context "when a new player's participation write fails on a foreign key" do
      let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Новичок" }).permit! }
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }

      before do
        allow_any_instance_of(GameParticipation).to receive(:save!).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
      end

      it "asks the judge to reload" do
        expect(result.errors).to eq([ I18n.t("game_protocols.stale_data") ])
      end

      it "leaves no new player behind" do
        expect { result }.not_to change(Player, :count)
      end
    end

    # An admin may remove a role while a judge has the form open.
    context "when a participation names a role that does not exist" do
      let(:participations_params) do
        ActionController::Parameters.new("1" => { player_name: "Алексей", role_code: "nope" }).permit!
      end
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }

      it "rolls back the game" do
        expect { result }.not_to change(Game, :count)
      end

      it "returns a failure with the validation message" do
        expect(result).to have_attributes(success: false, game: game, errors: [ "Возникли ошибки: Роль «nope» не найдена" ])
      end
    end

    context "when two seats are marked first killed" do
      let(:participations_params) do
        ActionController::Parameters.new(
          "1" => { player_name: "Алексей", first_shoot: "1" },
          "2" => { player_name: "Борис", first_shoot: "1" }
        ).permit!
      end
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }

      it "refuses the protocol with the reason" do
        expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.first_shoot_taken") ])
      end

      it "saves no game" do
        expect { result }.not_to change(Game, :count)
      end
    end

    context "when the live journal has started" do
      let!(:journal_game) { create(:game) }
      let!(:seated) { create(:game_participation, game: journal_game, player: existing_player, seat: 1) }
      let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Алексей", first_shoot: "1" }).permit! }

      before do
        create(:game_protocol_event, game: journal_game)
        described_class.call(game: journal_game, game_params: { game_number: journal_game.game_number }, participations_params: participations_params)
      end

      # The journal marks the first killed on a first-night kill; the form cannot fight it.
      it "ignores a submitted first killed" do
        expect(seated.reload.first_shoot).to be false
      end
    end

    context "when submitted attributes are sparse" do
      let(:participations_params) do
        ActionController::Parameters.new(
          "1" => {},
          "2" => { player_name: "  Алексей  " },
          "3" => { player_name: "   " }
        ).permit!
      end
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }
      let(:seated) { result.game.game_participations.find_by(seat: 2) }

      it "seats the player after a blank seat, matching the stripped name" do
        expect(seated.player).to eq(existing_player)
      end

      it "only creates the filled seat" do
        expect(result.game.game_participations.pluck(:seat)).to eq([ 2 ])
      end

      # As when autosave seats a player: the form of a game kept live posts nothing else.
      it "leaves unsubmitted attributes at their defaults" do
        expect(seated).to have_attributes(
          role_code: nil, plus: 0, minus: 0, best_move: nil, first_shoot: false, notes: nil, status: "alive", best_move_seats: nil
        )
      end
    end

    context "when one of several seats is cleared" do
      let_it_be(:boris) { create(:player, name: "Борис") }
      let!(:game_to_update) { create(:game) }
      let!(:kept) { create(:game_participation, game: game_to_update, player: existing_player, seat: 1) }
      let!(:cleared) { create(:game_participation, game: game_to_update, player: boris, seat: 2) }
      let(:participations_params) do
        ActionController::Parameters.new("1" => { player_name: "Алексей" }, "2" => { player_name: "" }).permit!
      end

      let!(:result) { described_class.call(game: game_to_update, game_params: {}, participations_params: participations_params) }

      it "removes only the cleared seat" do
        expect(game_to_update.game_participations.reload).to contain_exactly(kept)
      end

      it "returns the participation it saved and the one it removed" do
        expect(result.participations).to match([ kept, have_attributes(id: cleared.id, destroyed?: true) ])
      end
    end

    context "when saving raises a uniqueness race" do
      let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Гонка" }).permit! }
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }

      before do
        allow(Player).to receive(:find_or_create_by!).and_raise(ActiveRecord::RecordNotUnique, "duplicate player")
      end

      it "returns a failure with the error message" do
        expect(result).to have_attributes(success: false, errors: [ "duplicate player" ], participations: [])
      end

      it "rolls back the game" do
        expect { result }.not_to change(Game, :count)
      end
    end

    # The role may be removed between the check and the write.
    context "when a participation's write fails on a foreign key" do
      let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Алексей", role_code: "don" }).permit! }
      let(:result) { described_class.call(game: game, game_params: game_params, participations_params: participations_params) }

      before do
        allow_any_instance_of(GameParticipation).to receive(:save!).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
      end

      it "asks the judge to reload" do
        expect(result).to have_attributes(success: false, game: game, errors: [ I18n.t("game_protocols.stale_data") ], participations: [])
      end

      it "rolls back the game" do
        expect { result }.not_to change(Game, :count)
      end
    end

    context "when saving raises an unexpected error" do
      let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Сбой" }).permit! }

      before do
        allow(Player).to receive(:find_or_create_by!).and_raise(ArgumentError, "boom")
      end

      it "lets the error propagate" do
        expect {
          described_class.call(game: game, game_params: game_params, participations_params: participations_params)
        }.to raise_error(ArgumentError, "boom")
      end
    end

    context "when a seat is cleared to whitespace" do
      let!(:game_to_update) { create(:game) }
      let!(:participation) { create(:game_participation, game: game_to_update, player: existing_player, seat: 10) }
      let(:participations_params) { ActionController::Parameters.new("10" => { player_name: "   " }).permit! }

      it "removes the participation" do
        described_class.call(game: game_to_update, game_params: {}, participations_params: participations_params)
        expect(GameParticipation.exists?(participation.id)).to be false
      end
    end

    context "when legacy participations join a partly seated game" do
      let_it_be(:boris) { create(:player, name: "Борис") }
      let_it_be(:viktor) { create(:player, name: "Виктор") }
      let!(:game_to_update) { create(:game) }
      let!(:seated) { create(:game_participation, game: game_to_update, player: boris, seat: 1) }
      let!(:first_legacy) { create(:game_participation, game: game_to_update, player: existing_player, seat: nil) }
      let!(:second_legacy) { create(:game_participation, game: game_to_update, player: viktor, seat: nil) }
      let(:participations_params) do
        ActionController::Parameters.new(
          "1" => { player_name: "Борис" }, "2" => { player_name: "Алексей" }, "3" => { player_name: "Виктор" }
        ).permit!
      end

      before do
        described_class.call(game: game_to_update, game_params: {}, participations_params: participations_params)
      end

      it "assigns free seats in creation order, skipping taken ones" do
        expect([ seated, first_legacy, second_legacy ].map { |gp| gp.reload.seat }).to eq([ 1, 2, 3 ])
      end
    end

    context "when only seat ten is free for a legacy participation" do
      let_it_be(:players) { create_list(:player, 9) }
      let!(:game_to_update) { create(:game) }
      let!(:legacy) { create(:game_participation, game: game_to_update, player: existing_player, seat: nil) }
      let(:participations_params) do
        params = players.each_with_index.to_h { |player, idx| [ (idx + 1).to_s, { player_name: player.name } ] }
        ActionController::Parameters.new(params.merge("10" => { player_name: "Алексей" })).permit!
      end

      before do
        players.each_with_index { |player, idx| create(:game_participation, game: game_to_update, player: player, seat: idx + 1) }
      end

      it "assigns seat ten" do
        described_class.call(game: game_to_update, game_params: {}, participations_params: participations_params)
        expect(legacy.reload.seat).to eq(10)
      end

      context "when another legacy participation is left without a seat" do
        let!(:left_out) { create(:game_participation, game: game_to_update, player: create(:player, name: "Без места"), seat: nil) }
        let!(:result) { described_class.call(game: game_to_update, game_params: {}, participations_params: participations_params) }

        it "gives the seat to the one created first" do
          expect([ legacy, left_out ].map { |participation| participation.reload.seat }).to eq([ 10, nil ])
        end

        it "returns only the participations it wrote" do
          expect(result.participations.map(&:seat)).to eq((1..10).to_a)
        end
      end
    end

    context "when every seat is taken and a legacy participation has none" do
      let_it_be(:players) { create_list(:player, 10) }
      let!(:game_to_update) { create(:game) }
      let!(:legacy) { create(:game_participation, game: game_to_update, player: existing_player, seat: nil) }
      let(:result) { described_class.call(game: game_to_update, game_params: {}, participations_params: participations_params) }

      before do
        players.each_with_index { |player, idx| create(:game_participation, game: game_to_update, player: player, seat: idx + 1) }
      end

      context "when all seats stay filled" do
        let(:participations_params) do
          ActionController::Parameters.new(players.each_with_index.to_h { |player, idx| [ (idx + 1).to_s, { player_name: player.name } ] }).permit!
        end

        it "succeeds" do
          expect(result.success).to be true
        end

        it "leaves the legacy participation unseated" do
          result
          expect(legacy.reload.seat).to be_nil
        end
      end

      context "when all seats are cleared" do
        let(:participations_params) do
          ActionController::Parameters.new((1..10).to_h { |seat| [ seat.to_s, { player_name: "" } ] }).permit!
        end

        it "removes only the seated participations" do
          result
          expect(game_to_update.game_participations.reload).to contain_exactly(legacy)
        end
      end
    end

    context "when the live protocol journal has started" do
      let_it_be(:journal_game) { create(:game) }
      let_it_be(:seated_player) { create(:player, name: "На месте") }
      let_it_be(:seated) { create(:game_participation, game: journal_game, player: seated_player, seat: 3, role_code: nil) }
      let_it_be(:event) { create(:game_protocol_event, game: journal_game) }

      let(:params_for) { ->(seats) { ActionController::Parameters.new(seats).permit! } }
      let(:save) { ->(seats) { described_class.call(game: journal_game, game_params: { judge: "Новый судья" }, participations_params: params_for.call(seats)) } }

      it "refuses to change the player" do
        expect(save.call("3" => { player_name: "Другой" }).errors).to eq([ I18n.t("game_protocols.seat_locked", seat: 3) ])
      end

      it "keeps the player" do
        save.call("3" => { player_name: "Другой" })

        expect(seated.reload.player).to eq(seated_player)
      end

      it "saves nothing else" do
        save.call("3" => { player_name: "Другой" })

        expect(journal_game.reload.judge).not_to eq("Новый судья")
      end

      it "refuses to clear the seat" do
        expect(save.call("3" => { player_name: "" }).errors).to eq([ I18n.t("game_protocols.seat_locked", seat: 3) ])
      end

      it "refuses a form that leaves the seat out" do
        expect(save.call({}).success).to be(false)
      end

      it "keeps the seat when clearing is refused" do
        save.call("3" => { player_name: "" })

        expect(seated.reload).to be_persisted
      end

      it "still edits the role of the same player" do
        role = create(:role, code: "don_journal_form")
        save.call("3" => { player_name: "На месте", role_code: role.code })

        expect(seated.reload.role_code).to eq(role.code)
      end

      context "with a legacy participation that has no seat" do
        let!(:legacy) { create(:game_participation, game: journal_game, player: create(:player, name: "Без места"), seat: nil) }

        it "does not lock it when the form leaves it out" do
          expect(save.call("3" => { player_name: "На месте" }).success).to be(true)
        end

        it "still locks the seated player" do
          expect(save.call("3" => { player_name: "Другой" }).success).to be(false)
        end
      end

      it "allows the same player with stray spaces" do
        expect(save.call("3" => { player_name: " На месте " }).success).to be(true)
      end

      it "allows a player on an empty seat" do
        expect(save.call("3" => { player_name: "На месте" }, "5" => { player_name: "Новый" }).success).to be(true)
      end
    end

    context "when the journal has not started" do
      let_it_be(:free_game) { create(:game) }
      let_it_be(:seated) { create(:game_participation, game: free_game, player: create(:player, name: "Был"), seat: 3) }

      it "lets the form change the player" do
        params = ActionController::Parameters.new("3" => { player_name: "Стал" }).permit!
        described_class.call(game: free_game, game_params: {}, participations_params: params)

        expect(seated.reload.player.name).to eq("Стал")
      end
    end

    context "with stages" do
      let_it_be(:season) { create(:competition, :season, slug: "sezon-9") }
      let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Алексей" }).permit! }
      let(:stage_params) { {} }
      let(:result) do
        described_class.call(game: game, game_params: game_params.merge(competition_id: season.id).merge(stage_params), participations_params:)
      end

      context "when a stage is selected" do
        let_it_be(:stage) { create(:competition, :series, parent: season, name: "Серия 1") }
        let(:stage_params) { { stage_id: stage.id.to_s, new_stage_name: "" } }

        it "saves the game under the stage" do
          expect(result.game.reload.competition).to eq(stage)
        end
      end

      context "when no stage is selected" do
        let(:stage_params) { { stage_id: "", new_stage_name: "" } }

        it "saves the game under the competition" do
          expect(result.game.reload.competition).to eq(season)
        end
      end

      context "when a new stage is entered" do
        let(:stage_params) { { stage_id: "", new_stage_name: "Серия 2" } }

        it "creates the stage" do
          expect { result }.to change(Competition, :count).by(1)
        end

        it "saves the game under the new stage" do
          expect(result.game.reload.competition).to have_attributes(name: "Серия 2", parent: season, kind: "series")
        end
      end

      context "when a new stage is entered and the competition has numbered stages" do
        let_it_be(:second_stage) { create(:competition, :series, parent: season, name: "Серия 13", position: 2) }
        let_it_be(:first_stage) { create(:competition, :series, parent: season, name: "Серия 12", position: 1) }
        let(:stage_params) { { stage_id: "", new_stage_name: "Серия 14" } }

        it "lists the new stage last" do
          expect(season.children.ordered).to eq([ first_stage, second_stage, result.game.competition ])
        end
      end

      context "when a new stage is entered and a stage selected" do
        let_it_be(:stage) { create(:competition, :series, parent: season, name: "Серия 3") }
        let(:stage_params) { { stage_id: stage.id.to_s, new_stage_name: "Серия 4" } }

        it "saves the game under the new stage" do
          expect(result.game.reload.competition.name).to eq("Серия 4")
        end
      end

      context "when a new stage is entered without a competition" do
        let(:result) do
          described_class.call(game: game, game_params: game_params.merge(competition_id: "", new_stage_name: "Серия 5"), participations_params:)
        end

        it "creates no stage" do
          expect { result }.not_to change(Competition, :count)
        end

        it "returns a failure" do
          expect(result.success).to be false
        end
      end

      context "when a new stage is entered and no competition is given" do
        let(:result) do
          described_class.call(game: game, game_params: game_params.except(:competition_id).merge(new_stage_name: "Серия 11"), participations_params:)
        end

        it "returns a failure" do
          expect(result.success).to be false
        end
      end

      context "when a new stage is entered and the protocol fails to save" do
        let(:stage_params) { { stage_id: "", new_stage_name: "Серия 6" } }
        let(:participations_params) { ActionController::Parameters.new("1" => { player_name: "Алексей", minus: "-1" }).permit! }

        it "creates no stage" do
          expect { result }.not_to change(Competition, :count)
        end

        it "creates no game" do
          expect { result }.not_to change(Game, :count)
        end

        it "returns a failure" do
          expect(result.success).to be false
        end
      end

      context "when the new stage's name is taken under the competition" do
        let_it_be(:taken) { create(:competition, :series, parent: season, name: "Серия 7") }
        let(:stage_params) { { stage_id: "", new_stage_name: "Серия 7" } }

        it "creates no game" do
          expect { result }.not_to change(Game, :count)
        end

        it "tells the judge the name is taken" do
          expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stage_name_taken") ])
        end
      end

      context "when another judge saves the same new stage first" do
        let(:children) { instance_double(ActiveRecord::Associations::CollectionProxy) }
        let(:stage_params) { { stage_id: "", new_stage_name: "Серия 8" } }

        before do
          allow(Competition).to receive(:find).with(season.id).and_return(season)
          allow(season).to receive(:children).and_return(children)
          allow(children).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique)
        end

        it "tells the judge the name is taken" do
          expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stage_name_taken") ])
        end
      end

      context "when the new stage is invalid for another reason" do
        let_it_be(:unrelated) { create(:competition, :tournament, slug: "sezon-9-seriya-9") }
        let(:stage_params) { { stage_id: "", new_stage_name: "Серия 9" } }

        it "returns the stage's validation error" do
          expect(result).to have_attributes(success: false, errors: [ a_string_including("Slug уже существует") ])
        end
      end

      context "when the competition does not exist" do
        let(:result) do
          described_class.call(game: game, game_params: game_params.merge(competition_id: 0, new_stage_name: "Серия 10"), participations_params:)
        end

        it "raises not found" do
          expect { result }.to raise_error(ActiveRecord::RecordNotFound)
        end
      end
    end
  end
end
