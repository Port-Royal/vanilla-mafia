require "rails_helper"

RSpec.describe "Judge::Protocols#autosave" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:competition) { create(:competition, :series) }
  let_it_be(:role_don) { create(:role, code: "don", name: "Дон") }
  let_it_be(:player) { create(:player, name: "Тестовый") }

  let_it_be(:game) do
    create(:game, game_number: 1, competition: competition, judge: "Судья")
  end

  describe "PATCH /judge/protocols/:id/autosave" do
    context "when user is not signed in" do
      it "redirects to sign in" do
        patch autosave_judge_protocol_path(game), params: {
          scope: "game", field: "judge", value: "Новый"
        }

        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user is regular user" do
      let(:user) { create(:user) }

      before { sign_in user }

      it "returns not found" do
        patch autosave_judge_protocol_path(game), params: {
          scope: "game", field: "judge", value: "Новый"
        }

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is admin" do
      before { sign_in admin }

      context "with game field updates" do
        it "updates the judge field" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "judge", value: "Новый Ведущий"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["success"]).to be true
          expect(game.reload.judge).to eq("Новый Ведущий")
        end

        it "updates the game name" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "name", value: "Финал"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.name).to eq("Финал")
        end

        it "updates the result" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "result", value: "peace_victory"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload).to be_peace_victory
        end

        it "updates played_on" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "played_on", value: "2026-03-15"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.played_on).to eq(Date.new(2026, 3, 15))
        end

        it "updates competition_id" do
          other_competition = create(:competition, :series)

          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "competition_id", value: other_competition.id
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.competition_id).to eq(other_competition.id)
        end

        context "when picking a stage" do
          let_it_be(:stage) { create(:competition, :round, parent: competition) }
          let_it_be(:game) { create(:game, game_number: 2, competition: competition) }

          before do
            patch autosave_judge_protocol_path(game), params: { scope: "game", field: "stage_id", value: stage.id.to_s }, as: :json
          end

          it "responds with success" do
            expect(response).to have_http_status(:ok)
          end

          it "moves the game to the stage" do
            expect(game.reload.competition).to eq(stage)
          end
        end

        it "updates game_number" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "game_number", value: "42"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.game_number).to eq(42)
        end

        it "updates table_number" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "table_number", value: "5"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.table_number).to eq(5)
        end

        it "clears table_number when given an empty value" do
          game.update!(table_number: 2)

          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "table_number", value: ""
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.table_number).to be_nil
        end

        it "updates games_total" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "games_total", value: "8"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.games_total).to eq(8)
        end

        it "clears games_total when given an empty value" do
          game.update!(games_total: 8)

          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "games_total", value: ""
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(game.reload.games_total).to be_nil
        end

        it "rejects games_total below the game number" do
          game.update!(game_number: 5)

          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "games_total", value: "4"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(game.reload.games_total).to be_nil
        end

        %w[hide_roles hide_game_info hide_table_info hide_host_state].each do |setting|
          it "switches #{setting} on and off" do
            patch autosave_judge_protocol_path(game), params: { scope: "game", field: setting, value: "1" }, as: :json
            switched_on = game.reload.public_send(setting)
            patch autosave_judge_protocol_path(game), params: { scope: "game", field: setting, value: "0" }, as: :json

            expect([ switched_on, game.reload.public_send(setting) ]).to eq([ true, false ])
          end
        end

        # The competition may be deleted while the form is open.
        context "when the write fails on a foreign key" do
          before do
            allow_any_instance_of(Game).to receive(:save).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
            patch autosave_judge_protocol_path(game), params: { scope: "game", field: "competition_id", value: competition.id }, as: :json
          end

          it "answers with the inline error" do
            expect([ response.status, response.parsed_body ]).to eq([ 422, { "success" => false, "errors" => [ I18n.t("game_protocols.stale_data") ] } ])
          end
        end

        it "rejects disallowed fields" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "id", value: "999"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["success"]).to be false
        end

        it "returns errors for invalid values" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "result", value: "invalid_result"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["success"]).to be false
          expect(response.parsed_body["errors"]).to be_present
        end
      end

      context "with participation field updates" do
        it "creates a participation when player_name is set for an empty seat" do
          expect {
            patch autosave_judge_protocol_path(game), params: {
              scope: "participation", seat: 1, field: "player_name", value: "Тестовый"
            }, as: :json
          }.to change(GameParticipation, :count).by(1)

          expect(response).to have_http_status(:ok)
          participation = game.game_participations.find_by(seat: 1)
          expect(participation.player).to eq(player)
        end

        it "creates a new player when name does not match existing" do
          expect {
            patch autosave_judge_protocol_path(game), params: {
              scope: "participation", seat: 2, field: "player_name", value: "Новичок"
            }, as: :json
          }.to change(Player, :count).by(1)

          expect(response).to have_http_status(:ok)
          participation = game.game_participations.find_by(seat: 2)
          expect(participation.player.name).to eq("Новичок")
        end

        it "updates role_code on existing participation" do
          participation = create(:game_participation, game: game, player: player, seat: 3)

          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 3, field: "role_code", value: "don"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(participation.reload.role_code).to eq("don")
        end

        # The game may be deleted while the form is open.
        context "when seating a player fails on a foreign key" do
          before do
            allow_any_instance_of(GameParticipation).to receive(:save).and_raise(ActiveRecord::InvalidForeignKey, "FOREIGN KEY constraint failed")
            patch autosave_judge_protocol_path(game), params: { scope: "participation", seat: 1, field: "player_name", value: "Тестовый" }, as: :json
          end

          it "answers with the inline error" do
            expect([ response.status, response.parsed_body ]).to eq([ 422, { "success" => false, "errors" => [ I18n.t("game_protocols.stale_data") ] } ])
          end
        end

        # An admin may remove a role while a judge has the form open.
        context "with a role code that names no role" do
          let!(:participation) { create(:game_participation, game: game, player: player, seat: 3, role: role_don) }

          before do
            patch autosave_judge_protocol_path(game), params: {
              scope: "participation", seat: 3, field: "role_code", value: "nope"
            }, as: :json
          end

          it "answers with the inline error" do
            expect([ response.status, response.parsed_body ]).to eq([ 422, { "success" => false, "errors" => [ "Роль «nope» не найдена" ] } ])
          end

          it "keeps the stored role" do
            expect(participation.reload.role_code).to eq("don")
          end
        end

        it "updates numeric fields" do
          participation = create(:game_participation, game: game, player: player, seat: 4)

          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 4, field: "plus", value: "1.5"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(participation.reload.plus).to eq(1.5)
        end

        it "rejects win field (removed from form)" do
          participation = create(:game_participation, game: game, player: player, seat: 5)

          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 5, field: "win", value: "1"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
        end

        it "updates notes" do
          participation = create(:game_participation, game: game, player: player, seat: 6)

          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 6, field: "notes", value: "Хороший ход"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(participation.reload.notes).to eq("Хороший ход")
        end

        it "updates status" do
          participation = create(:game_participation, game: game, player: player, seat: 8)

          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 8, field: "status", value: "voted_out"
          }, as: :json

          expect(response).to have_http_status(:ok)
          expect(participation.reload.status).to eq("voted_out")
        end

        it "removes participation when player_name is cleared" do
          create(:game_participation, game: game, player: player, seat: 7)

          expect {
            patch autosave_judge_protocol_path(game), params: {
              scope: "participation", seat: 7, field: "player_name", value: ""
            }, as: :json
          }.to change(GameParticipation, :count).by(-1)

          expect(response).to have_http_status(:ok)
        end

        it "rejects disallowed participation fields" do
          create(:game_participation, game: game, player: player, seat: 8)

          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 8, field: "game_id", value: "999"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["success"]).to be false
        end

        it "rejects missing seat" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", field: "role_code", value: "don"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["success"]).to be false
        end

        it "rejects out-of-range seat" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 11, field: "role_code", value: "don"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["success"]).to be false
        end

        it "returns error for participation update without existing player when field is not player_name" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 9, field: "role_code", value: "don"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["success"]).to be false
        end
      end

      context "with a negative minus" do
        let!(:participation) { create(:game_participation, game: game, player: player, seat: 5, minus: 1) }

        before do
          patch autosave_judge_protocol_path(game), params: { scope: "participation", seat: 5, field: "minus", value: "-1" }, as: :json
        end

        it "rejects it with the validation message" do
          expect([ response.status, response.parsed_body ]).to eq([ 422, { "success" => false, "errors" => [ "Минус может иметь значение большее или равное 0" ] } ])
        end

        it "keeps the stored minus" do
          expect(participation.reload.minus).to eq(1)
        end
      end

      context "with best_move_seats, which the form no longer has" do
        let!(:participation) { create(:game_participation, game: game, player: player, seat: 5, best_move_seats: [ 3, 7 ]) }

        before do
          patch autosave_judge_protocol_path(game), params: { scope: "participation", seat: 5, field: "best_move_seats", value: "0" }, as: :json
        end

        it "rejects the field" do
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "keeps the stored values" do
          expect(participation.reload.best_move_seats).to eq([ 3, 7 ])
        end
      end

      # A game typed in from paper has no journal to mark the first killed, so the form marks it.
      context "with first_shoot" do
        let!(:participation) { create(:game_participation, game: game, player: player, seat: 5) }
        let!(:marked) { create(:game_participation, game: game, seat: 2, first_shoot: true) }
        let(:autosave) do
          -> { patch autosave_judge_protocol_path(game), params: { scope: "participation", seat: 5, field: "first_shoot", value: "1" }, as: :json }
        end

        context "without a live journal" do
          before { autosave.call }

          it "succeeds" do
            expect(response.parsed_body).to eq("success" => true)
          end

          it "moves the mark to the seat" do
            expect([ participation.reload.first_shoot, marked.reload.first_shoot ]).to eq([ true, false ])
          end
        end

        context "with a live journal" do
          before do
            create(:game_protocol_event, game: game)
            autosave.call
          end

          it "rejects the field with the reason" do
            expect([ response.status, response.parsed_body ])
              .to eq([ 422, { "success" => false, "errors" => [ I18n.t("game_protocols.first_shoot_from_journal") ] } ])
          end

          it "keeps the journal's mark" do
            expect([ participation.reload.first_shoot, marked.reload.first_shoot ]).to eq([ false, true ])
          end
        end
      end

      context "with invalid scope" do
        it "returns error" do
          patch autosave_judge_protocol_path(game), params: {
            scope: "invalid", field: "name", value: "test"
          }, as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["success"]).to be false
        end
      end
    end

    context "when user is judge" do
      before { sign_in judge }

      it "updates the game field" do
        patch autosave_judge_protocol_path(game), params: {
          scope: "game", field: "judge", value: "Мария"
        }, as: :json

        expect(response).to have_http_status(:ok)
        expect(game.reload.judge).to eq("Мария")
      end
    end
  end
end
