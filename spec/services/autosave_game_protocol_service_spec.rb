require "rails_helper"

RSpec.describe AutosaveGameProtocolService do
  let_it_be(:competition) { create(:competition, :series) }
  let_it_be(:role_don) { create(:role, code: "don", name: "Дон") }
  let_it_be(:player) { create(:player, name: "Тестовый") }
  let_it_be(:game) { create(:game, game_number: 1, competition: competition, judge: "Судья") }

  describe ".call" do
    context "with unknown scope" do
      let(:result) { described_class.call(game: game, scope: "unknown", field: "name", value: "x") }

      it "returns failure" do
        expect(result.success).to be false
      end

      it "includes error message" do
        expect(result.errors).to eq([ "Unknown scope: unknown" ])
      end
    end

    context "with game scope" do
      context "when field is allowed" do
        let(:result) { described_class.call(game: game, scope: "game", field: "judge", value: "Другой") }

        it "returns no errors" do
          expect(result.errors).to eq([])
        end

        it "updates judge" do
          result = described_class.call(game: game, scope: "game", field: "judge", value: "Новый")

          expect(result.success).to be true
          expect(game.reload.judge).to eq("Новый")
        end

        it "updates name" do
          result = described_class.call(game: game, scope: "game", field: "name", value: "Финал")

          expect(result.success).to be true
          expect(game.reload.name).to eq("Финал")
        end

        it "updates result" do
          result = described_class.call(game: game, scope: "game", field: "result", value: "peace_victory")

          expect(result.success).to be true
          expect(game.reload).to be_peace_victory
        end

        it "updates played_on" do
          result = described_class.call(game: game, scope: "game", field: "played_on", value: "2026-03-15")

          expect(result.success).to be true
          expect(game.reload.played_on).to eq(Date.new(2026, 3, 15))
        end

        it "updates competition_id" do
          other = create(:competition, :series)
          result = described_class.call(game: game, scope: "game", field: "competition_id", value: other.id)

          expect(result.success).to be true
          expect(game.reload.competition_id).to eq(other.id)
        end

        {
          "table_number" => [ "3", 3 ],
          "games_total" => [ "12", 12 ],
          "hide_roles" => [ "1", true ],
          "hide_game_info" => [ "1", true ],
          "hide_table_info" => [ "1", true ],
          "hide_host_state" => [ "1", true ]
        }.each do |field, (value, stored)|
          it "updates #{field}" do
            result = described_class.call(game: game, scope: "game", field: field, value: value)

            expect(result.success).to be true
            expect(game.reload.public_send(field)).to eq(stored)
          end
        end

        it "updates game_number" do
          result = described_class.call(game: game, scope: "game", field: "game_number", value: "42")

          expect(result.success).to be true
          expect(game.reload.game_number).to eq(42)
        end
      end

      context "when field is stage_id" do
        let_it_be(:stage) { create(:competition, :round, parent: competition) }
        let_it_be(:game) { create(:game, game_number: 2, competition: competition) }
        let(:result) { described_class.call(game: game, scope: "game", field: "stage_id", value: stage.id.to_s) }

        it "returns success" do
          expect(result.success).to be true
        end

        it "moves the game to the stage" do
          expect { result }.to change { game.reload.competition_id }.from(competition.id).to(stage.id)
        end
      end

      context "when stage_id is blank" do
        let_it_be(:stage) { create(:competition, :round, parent: competition) }
        let_it_be(:game) { create(:game, game_number: 2, competition: stage) }
        let(:result) { described_class.call(game: game, scope: "game", field: "stage_id", value: "") }

        it "returns success" do
          expect(result.success).to be true
        end

        it "keeps the competition" do
          expect { result }.not_to change { game.reload.competition_id }
        end
      end

      context "when stage_id points to no competition" do
        let_it_be(:game) { create(:game, game_number: 2, competition: competition) }
        let(:result) { described_class.call(game: game, scope: "game", field: "stage_id", value: "0") }

        it "returns failure" do
          expect(result.success).to be false
        end

        it "keeps the competition" do
          expect { result }.not_to change { game.reload.competition_id }
        end
      end

      context "when field is new_stage_name" do
        let(:result) { described_class.call(game: game, scope: "game", field: "new_stage_name", value: "Финал") }

        it "returns failure" do
          expect(result.success).to be false
        end

        it "creates no stage" do
          expect { result }.not_to change(Competition, :count)
        end
      end

      context "when field is disallowed" do
        let(:result) { described_class.call(game: game, scope: "game", field: "id", value: "999") }

        it "returns failure" do
          expect(result.success).to be false
        end

        it "includes field error" do
          expect(result.errors).to eq([ "Field not allowed: id" ])
        end
      end

      # The competition may be deleted while the form is open.
      context "when the write fails on a foreign key" do
        let(:result) { described_class.call(game: game, scope: "game", field: "competition_id", value: competition.id) }

        before do
          allow_any_instance_of(Game).to receive(:save).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
        end

        it "asks the judge to reload" do
          expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stale_data") ])
        end
      end

      context "when the write fails for another reason" do
        before { allow_any_instance_of(Game).to receive(:save).and_raise(ArgumentError, "bug") }

        it "lets the error through" do
          expect { described_class.call(game: game, scope: "game", field: "judge", value: "Другой") }.to raise_error(ArgumentError, "bug")
        end
      end

      context "when value is invalid" do
        let(:result) { described_class.call(game: game, scope: "game", field: "result", value: "bad") }

        it "returns failure" do
          expect(result.success).to be false
        end

        it "includes validation errors" do
          expect(result.errors).to eq([ "Результат имеет непредусмотренное значение" ])
        end
      end
    end

    context "with participation scope" do
      context "when field is player_name" do
        it "creates participation with existing player" do
          result = described_class.call(
            game: game, scope: "participation", field: "player_name", value: "Тестовый", seat: 1
          )

          expect(result.success).to be true
          expect(game.game_participations.find_by(seat: 1).player).to eq(player)
        end

        it "creates participation with new player" do
          expect {
            described_class.call(
              game: game, scope: "participation", field: "player_name", value: "Новичок", seat: 2
            )
          }.to change(Player, :count).by(1)
        end

        it "removes participation when value is blank" do
          create(:game_participation, game: game, player: player, seat: 3)

          expect {
            described_class.call(
              game: game, scope: "participation", field: "player_name", value: "", seat: 3
            )
          }.to change(GameParticipation, :count).by(-1)
        end

        it "matches an existing player by stripped name" do
          described_class.call(
            game: game, scope: "participation", field: "player_name", value: "  Тестовый  ", seat: 1
          )

          expect(game.game_participations.find_by(seat: 1).player).to eq(player)
        end

        it "returns no errors when seating a player" do
          result = described_class.call(
            game: game, scope: "participation", field: "player_name", value: "Тестовый", seat: 1
          )

          expect(result.errors).to eq([])
        end

        it "removes participation when value is nil" do
          create(:game_participation, game: game, player: player, seat: 3)

          expect {
            described_class.call(
              game: game, scope: "participation", field: "player_name", value: nil, seat: 3
            )
          }.to change(GameParticipation, :count).by(-1)
        end

        it "returns no errors when removing a participation" do
          result = described_class.call(
            game: game, scope: "participation", field: "player_name", value: "", seat: 10
          )

          expect(result.errors).to eq([])
        end

        it "succeeds when removing nonexistent participation" do
          result = described_class.call(
            game: game, scope: "participation", field: "player_name", value: "", seat: 10
          )

          expect(result.success).to be true
        end

        # The game may be deleted while the form is open.
        context "when the write fails on a foreign key" do
          let(:result) { described_class.call(game: game, scope: "participation", field: "player_name", value: "Тестовый", seat: 1) }

          before do
            allow_any_instance_of(GameParticipation).to receive(:save).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
          end

          it "asks the judge to reload" do
            expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stale_data") ])
          end

          it "keeps the existing player found by name" do
            expect { result }.not_to change { Player.exists?(player.id) }.from(true)
          end

          context "when the name is new" do
            let(:result) { described_class.call(game: game, scope: "participation", field: "player_name", value: "Новичок", seat: 2) }

            it "asks the judge to reload" do
              expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stale_data") ])
            end

            it "leaves no player behind" do
              expect { result }.not_to change(Player, :count)
            end
          end
        end

        context "when the game was deleted while the form was open" do
          let(:deleted_game) { create(:game, game_number: 7, competition: competition) }
          let(:result) { described_class.call(game: deleted_game, scope: "participation", field: "player_name", value: "Новичок", seat: 2) }

          before { Game.where(id: deleted_game.id).delete_all }

          it "asks the judge to reload" do
            expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stale_data") ])
          end

          it "leaves no player behind" do
            expect { result }.not_to change(Player, :count)
          end
        end

        context "when the seat fails validation" do
          let(:result) { described_class.call(game: game, scope: "participation", field: "player_name", value: "Новичок", seat: 2) }

          before do
            allow_any_instance_of(GameParticipation).to receive(:save).and_wrap_original do |original|
              original.receiver.errors.add(:base, "Seat is taken")
              false
            end
          end

          it "returns the seat's errors" do
            expect(result).to have_attributes(success: false, errors: [ "Seat is taken" ])
          end

          it "leaves no player behind" do
            expect { result }.not_to change(Player, :count)
          end
        end

        context "when the new player fails validation" do
          before { allow_any_instance_of(Player).to receive(:valid?).and_return(false) }

          it "lets the error through" do
            expect { described_class.call(game: game, scope: "participation", field: "player_name", value: "Новичок", seat: 2) }.to raise_error(ActiveRecord::RecordInvalid)
          end
        end

        context "when the write fails for another reason" do
          before { allow_any_instance_of(GameParticipation).to receive(:save).and_raise(ArgumentError, "bug") }

          it "lets the error through" do
            expect { described_class.call(game: game, scope: "participation", field: "player_name", value: "Тестовый", seat: 1) }.to raise_error(ArgumentError, "bug")
          end
        end
      end

      context "when field is a regular attribute" do
        let!(:participation) { create(:game_participation, game: game, player: player, seat: 4) }

        it "updates role_code" do
          result = described_class.call(
            game: game, scope: "participation", field: "role_code", value: "don", seat: 4
          )

          expect(result.success).to be true
          expect(participation.reload.role_code).to eq("don")
        end

        # An admin may remove a role while a judge has the form open.
        context "with a role code that names no role" do
          let(:result) { described_class.call(game: game, scope: "participation", field: "role_code", value: "nope", seat: 4) }

          it "rejects it with the validation message" do
            expect(result).to have_attributes(success: false, errors: [ "Роль «nope» не найдена" ])
          end

          it "keeps the stored role" do
            expect { result }.not_to change { participation.reload.role_code }
          end
        end

        # The role may be removed between the check and the write.
        context "when the write still fails on a foreign key" do
          let(:result) { described_class.call(game: game, scope: "participation", field: "role_code", value: "don", seat: 4) }

          before do
            allow_any_instance_of(GameParticipation).to receive(:save).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
          end

          it "asks the judge to reload" do
            expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stale_data") ])
          end
        end

        context "when the write fails for another reason" do
          before { allow_any_instance_of(GameParticipation).to receive(:save).and_raise(ArgumentError, "bug") }

          it "lets the error through" do
            expect { described_class.call(game: game, scope: "participation", field: "role_code", value: "don", seat: 4) }.to raise_error(ArgumentError, "bug")
          end
        end

        it "updates plus" do
          result = described_class.call(
            game: game, scope: "participation", field: "plus", value: "1.5", seat: 4
          )

          expect(result.success).to be true
          expect(participation.reload.plus).to eq(1.5)
        end

        it "updates minus" do
          result = described_class.call(
            game: game, scope: "participation", field: "minus", value: "0.5", seat: 4
          )

          expect(result.success).to be true
          expect(participation.reload.minus).to eq(0.5)
        end

        it "updates best_move" do
          result = described_class.call(
            game: game, scope: "participation", field: "best_move", value: "0.4", seat: 4
          )

          expect(result.success).to be true
          expect(participation.reload.best_move).to eq(0.4)
        end

        it "rejects win (removed from protocol form)" do
          result = described_class.call(
            game: game, scope: "participation", field: "win", value: "1", seat: 4
          )

          expect(result.success).to be false
        end


        it "updates notes" do
          result = described_class.call(
            game: game, scope: "participation", field: "notes", value: "Комментарий", seat: 4
          )

          expect(result.success).to be true
          expect(participation.reload.notes).to eq("Комментарий")
        end

        context "with a negative minus" do
          let(:result) { described_class.call(game: game, scope: "participation", field: "minus", value: "-1", seat: 4) }

          it "rejects it with the validation message" do
            expect(result).to have_attributes(success: false, errors: [ "Минус может иметь значение большее или равное 0" ])
          end

          it "keeps the stored minus" do
            expect { result }.not_to change { participation.reload.minus }
          end
        end

        # The live protocol writes them, and the form no longer has them.
        context "with best_move_seats" do
          let(:result) { described_class.call(game: game, scope: "participation", field: "best_move_seats", value: "1", seat: 4) }

          before { participation.update!(best_move_seats: [ 3, 7 ]) }

          it "rejects the field" do
            expect(result).to have_attributes(success: false, errors: [ "Field not allowed: best_move_seats" ])
          end

          it "keeps the stored values" do
            expect { result }.not_to change { participation.reload.best_move_seats }
          end
        end

        context "with first_shoot" do
          let!(:other) { create(:game_participation, game: game, seat: 7, first_shoot: true) }
          let(:value) { "1" }
          let(:result) { described_class.call(game: game, scope: "participation", field: "first_shoot", value: value, seat: 4) }

          context "when the seat is marked" do
            before { result }

            it "succeeds" do
              expect(result).to have_attributes(success: true, errors: [])
            end

            # A game has one first killed, so marking a seat moves the mark there.
            it "marks only that seat" do
              expect([ participation.reload.first_shoot, other.reload.first_shoot ]).to eq([ true, false ])
            end
          end

          context "when the seat is already marked" do
            before do
              participation.update!(first_shoot: true)
              result
            end

            it "keeps its mark" do
              expect([ participation.reload.first_shoot, other.reload.first_shoot ]).to eq([ true, false ])
            end
          end

          context "when the seat fails to save" do
            before { participation.update_column(:minus, -1) }

            it "returns its errors" do
              expect([ result.success, result.errors ]).to eq([ false, [ "Минус может иметь значение большее или равное 0" ] ])
            end

            it "leaves the mark where it was" do
              expect { result }.not_to change { other.reload.first_shoot }
            end
          end

          context "when the write fails on a foreign key" do
            before do
              allow_any_instance_of(GameParticipation).to receive(:save).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
            end

            it "asks the judge to reload" do
              expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.stale_data") ])
            end

            it "leaves the mark where it was" do
              expect { result }.not_to change { other.reload.first_shoot }
            end
          end

          context "when the seat is unmarked" do
            let(:value) { "0" }

            # A game saved before the form kept one mark may have two: unmarking one leaves the other alone.
            before do
              participation.update!(first_shoot: true)
              result
            end

            it "takes the mark off the seat only" do
              expect([ participation.reload.first_shoot, other.reload.first_shoot ]).to eq([ false, true ])
            end
          end

          context "when the live journal has started" do
            before { create(:game_protocol_event, game: game) }

            it "rejects the field with the reason" do
              expect(result).to have_attributes(success: false, errors: [ I18n.t("game_protocols.first_shoot_from_journal") ])
            end

            it "keeps the stored marks" do
              expect { result }.not_to change { [ participation.reload.first_shoot, other.reload.first_shoot ] }
            end
          end
        end

        it "updates status" do
          result = described_class.call(
            game: game, scope: "participation", field: "status", value: "killed_by_mafia", seat: 4
          )

          expect(result.success).to be true
          expect(participation.reload.status).to eq("killed_by_mafia")
        end

        it "rejects an unknown status value without raising" do
          result = described_class.call(
            game: game, scope: "participation", field: "status", value: "vaporized", seat: 4
          )

          expect(result.success).to be false
          expect(result.errors).to eq([ "Invalid status: vaporized" ])
          expect(participation.reload.status).to eq("alive")
        end
      end

      context "when field is disallowed" do
        let!(:participation) { create(:game_participation, game: game, player: player, seat: 5) }

        let(:result) do
          described_class.call(
            game: game, scope: "participation", field: "game_id", value: "999", seat: 5
          )
        end

        it "returns failure" do
          expect(result.success).to be false
        end

        it "includes field error" do
          expect(result.errors).to eq([ "Field not allowed: game_id" ])
        end
      end

      context "when the player already sits at another seat" do
        let!(:participation) { create(:game_participation, game: game, player: player, seat: 6) }

        let(:result) do
          described_class.call(
            game: game, scope: "participation", field: "player_name", value: "Тестовый", seat: 7
          )
        end

        it "returns failure with validation errors" do
          expect(result.success).to be false
          expect(result.errors).to eq([ "Player уже существует" ])
        end

        it "does not seat the player twice" do
          result
          expect(game.game_participations.where(player: player).pluck(:seat)).to eq([ 6 ])
        end
      end

      context "when seat is passed as a string" do
        let!(:participation) { create(:game_participation, game: game, player: player, seat: 4) }

        let(:result) do
          described_class.call(
            game: game, scope: "participation", field: "notes", value: "Строка", seat: "4"
          )
        end

        it "updates the participation at that seat" do
          expect(result).to have_attributes(success: true, errors: [])
          expect(participation.reload.notes).to eq("Строка")
        end
      end

      context "when seat is zero" do
        let(:result) do
          described_class.call(
            game: game, scope: "participation", field: "role_code", value: "don", seat: 0
          )
        end

        it "rejects the seat" do
          expect(result.errors).to eq([ "Invalid seat" ])
        end
      end

      context "when seat is nil" do
        let(:result) do
          described_class.call(
            game: game, scope: "participation", field: "role_code", value: "don", seat: nil
          )
        end

        it "returns failure" do
          expect(result.success).to be false
        end

        it "includes error message" do
          expect(result.errors).to eq([ "Invalid seat" ])
        end
      end

      context "when seat is out of range" do
        let(:result) do
          described_class.call(
            game: game, scope: "participation", field: "role_code", value: "don", seat: 11
          )
        end

        it "returns failure" do
          expect(result.success).to be false
        end

        it "includes error message" do
          expect(result.errors).to eq([ "Invalid seat" ])
        end
      end

      context "when no participation exists at seat" do
        let(:result) do
          described_class.call(
            game: game, scope: "participation", field: "role_code", value: "don", seat: 9
          )
        end

        it "returns failure" do
          expect(result.success).to be false
        end

        it "includes error message" do
          expect(result.errors).to eq([ "No participation at seat 9" ])
        end
      end
    end

    context "when the live protocol journal has started" do
      let_it_be(:journal_game) { create(:game) }
      let_it_be(:seated_player) { create(:player, name: "На месте") }
      let_it_be(:role_don_for_journal) { create(:role, code: "don_journal") }
      let_it_be(:seated) { create(:game_participation, game: journal_game, player: seated_player, seat: 3, role_code: nil) }
      let_it_be(:event) { create(:game_protocol_event, game: journal_game) }

      let(:autosave) { ->(field, value, seat = 3) { described_class.call(game: journal_game, scope: "participation", field:, value:, seat:) } }

      it "refuses to change the player" do
        expect(autosave.call("player_name", "Другой").errors).to eq([ I18n.t("game_protocols.seat_locked", seat: 3) ])
      end

      it "keeps the player" do
        autosave.call("player_name", "Другой")

        expect(seated.reload.player).to eq(seated_player)
      end

      it "does not create the other player" do
        expect { autosave.call("player_name", "Другой") }.not_to change(Player, :count)
      end

      it "refuses to remove the player" do
        expect(autosave.call("player_name", " ").success).to be(false)
      end

      it "keeps the seat when removal is refused" do
        autosave.call("player_name", "")

        expect(seated.reload).to be_persisted
      end

      it "allows the same player again" do
        expect(autosave.call("player_name", " На месте ").success).to be(true)
      end

      it "allows a player on an empty seat" do
        expect(autosave.call("player_name", "Новый", 5).success).to be(true)
      end

      it "allows clearing an empty seat" do
        expect(autosave.call("player_name", "", 5).success).to be(true)
      end

      it "still edits the role" do
        expect(autosave.call("role_code", "don_journal").success).to be(true)
      end
    end
  end
end
