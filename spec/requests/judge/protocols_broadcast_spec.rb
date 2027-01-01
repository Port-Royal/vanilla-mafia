require "rails_helper"

RSpec.describe "GameProtocol broadcasting" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:competition) { create(:competition, :series) }
  let_it_be(:role) { create(:role, code: "don_broadcast", name: "Дон") }
  let_it_be(:player) { create(:player, name: "Тестовый Broadcast") }

  let_it_be(:game) do
    create(:game, game_number: 1, competition: competition, judge: "Судья")
  end

  before { sign_in admin }

  describe "PATCH /judge/protocols/:id/autosave" do
    context "when updating a game field" do
      it "broadcasts the update to the game channel" do
        expect {
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "judge", value: "Новый Ведущий"
          }, as: :json
        }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(
          hash_including(
            scope: "game",
            field: "judge",
            value: "Новый Ведущий"
          )
        )
      end
    end

    context "when hiding the phase and the timer" do
      it "tells the overlay" do
        expect {
          patch autosave_judge_protocol_path(game), params: { scope: "game", field: "hide_host_state", value: "1" }, as: :json
        }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with({ scope: "game", field: "hide_host_state", value: "1" })
      end
    end

    context "when changing the competition" do
      let_it_be(:other_competition) { create(:competition, :series, name: "Кубок Зимы") }

      it "broadcasts the competition name for the overlay" do
        expect {
          patch autosave_judge_protocol_path(game), params: { scope: "game", field: "competition_id", value: other_competition.id.to_s }, as: :json
        }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(
          { scope: "game", field: "competition", value: "Кубок Зимы" }
        )
      end
    end

    context "when picking a stage" do
      let_it_be(:stage) { create(:competition, :round, parent: competition, name: "Финал") }
      let_it_be(:game) { create(:game, game_number: 2, competition: competition) }

      it "broadcasts the stage name for the overlay" do
        expect {
          patch autosave_judge_protocol_path(game), params: { scope: "game", field: "stage_id", value: stage.id.to_s }, as: :json
        }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(
          { scope: "game", field: "competition", value: "Финал" }
        )
      end
    end

    context "when clearing the stage" do
      let_it_be(:stage) { create(:competition, :round, parent: competition, name: "Финал") }
      let_it_be(:game) { create(:game, game_number: 2, competition: stage) }

      it "broadcasts the parent competition name for the overlay" do
        expect {
          patch autosave_judge_protocol_path(game), params: { scope: "game", field: "stage_id", value: competition.id.to_s }, as: :json
        }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(
          { scope: "game", field: "competition", value: competition.name }
        )
      end
    end

    context "when switching a display setting" do
      it "broadcasts the update to the game channel" do
        expect {
          patch autosave_judge_protocol_path(game), params: { scope: "game", field: "hide_game_info", value: "1" }, as: :json
        }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(
          hash_including(scope: "game", field: "hide_game_info", value: "1")
        )
      end
    end

    context "when updating a participation field" do
      let!(:participation) do
        create(:game_participation, game: game, player: player, seat: 1)
      end

      it "broadcasts the update to the game channel" do
        expect {
          patch autosave_judge_protocol_path(game), params: {
            scope: "participation", seat: 1, field: "role_code", value: "don_broadcast"
          }, as: :json
        }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(
          hash_including(
            scope: "participation",
            field: "role_code",
            value: "don_broadcast",
            seat: 1
          )
        )
      end
    end

    context "when the update fails" do
      it "does not broadcast" do
        expect {
          patch autosave_judge_protocol_path(game), params: {
            scope: "game", field: "result", value: "invalid_result"
          }, as: :json
        }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel)
      end
    end
  end

  # GameProtocolChannel admits anyone while the game runs, so an autosave goes out only for a field the overlay shows.
  describe "the fields an autosave sends to the public channel" do
    let_it_be(:game) { create(:game, game_number: 4, competition:) }
    let_it_be(:participation) { create(:game_participation, game:, player:, seat: 1) }

    let(:autosave) do
      lambda do |scope, field, value|
        seat = 1 if scope == "participation"
        patch autosave_judge_protocol_path(game), params: { scope:, field:, value:, seat: }.compact, as: :json
      end
    end

    context "when the judge writes notes" do
      it "broadcasts nothing" do
        expect { autosave.call("participation", "notes", "дон, предупреждён") }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel)
      end

      it "saves them" do
        expect { autosave.call("participation", "notes", "дон, предупреждён") }.to change { participation.reload.notes }.to("дон, предупреждён")
      end
    end

    # competition_id, stage_id and role_code are allowlisted too; the contexts above cover them.
    {
      "game_number" => "7", "games_total" => "10", "table_number" => "3", "judge" => "Другой ведущий",
      "hide_game_info" => "1", "hide_table_info" => "1", "hide_host_state" => "1"
    }.each do |field, value|
      context "when autosaving the game's #{field}" do
        it "broadcasts it" do
          expect { autosave.call("game", field, value) }.to have_broadcasted_to(game).from_channel(GameProtocolChannel)
            .with({ scope: "game", field:, value: })
        end
      end
    end

    { "player_name" => "Новый Игрок", "status" => "voted_out" }.each do |field, value|
      context "when autosaving a seat's #{field}" do
        it "broadcasts it" do
          expect { autosave.call("participation", field, value) }.to have_broadcasted_to(game).from_channel(GameProtocolChannel)
            .with({ scope: "participation", field:, value:, seat: 1 })
        end
      end
    end

    shared_examples "an autosave kept off the public channel" do
      subject(:save) { autosave.call(scope, field, value) }

      it "saves the field" do
        save
        expect(response).to have_http_status(:ok)
      end

      it "broadcasts nothing" do
        expect { save }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel)
      end
    end

    { "plus" => "0.5", "minus" => "0.25", "best_move" => "0.5", "first_shoot" => "1" }.each do |seat_field, seat_value|
      context "when autosaving a seat's #{seat_field}" do
        let(:scope) { "participation" }
        let(:field) { seat_field }
        let(:value) { seat_value }

        it_behaves_like "an autosave kept off the public channel"
      end
    end

    { "played_on" => "2026-12-01", "name" => "Финал вечера" }.each do |game_field, game_value|
      context "when autosaving the game's #{game_field}" do
        let(:scope) { "game" }
        let(:field) { game_field }
        let(:value) { game_value }

        it_behaves_like "an autosave kept off the public channel"
      end
    end

    # The phase tells the overlay the game is over; the result itself is not shown.
    context "when autosaving the result" do
      it "broadcasts no result field" do
        expect { autosave.call("game", "result", "draw") }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel)
          .with(hash_including(field: "result"))
      end
    end
  end

  # Two judges may save the same field at the same moment, and the earlier save may be the later one to tell the overlay.
  describe "the value an autosave sends" do
    let_it_be(:other_competition) { create(:competition, :series, name: "Кубок Весны") }
    let_it_be(:other_player) { create(:player, name: "Соседний Игрок") }

    let(:game) { create(:game, game_number: 5, games_total: 9, table_number: 2, judge: "Судья", competition:) }
    let(:participation) { create(:game_participation, game:, player:, seat: 1, role_code: nil) }
    let(:sent) { [] }
    let(:game_message) { ->(field, value) { { scope: "game", field:, value: } } }
    let(:seat_message) { ->(field, value) { { scope: "participation", seat: 1, field:, value: } } }
    let(:autosave) do
      lambda do |scope, field, value|
        seat = { seat: 1 } if scope == "participation"
        patch autosave_judge_protocol_path(game), params: { scope:, field:, value:, **seat }, as: :json
      end
    end
    # What another request writes between this one's save and its message.
    let(:after_save) do
      lambda do |&write|
        allow(AutosaveGameProtocolService).to receive(:call).and_wrap_original { |save, **args| save.call(**args).tap { write.call } }
      end
    end

    before do
      participation
      allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| sent << payload }
    end

    {
      "game_number" => [ "6", { game_number: 7 }, "7" ], "games_total" => [ "10", { games_total: 11 }, "11" ],
      "table_number" => [ "3", { table_number: 4 }, "4" ], "judge" => [ "Первый", { judge: "Второй" }, "Второй" ],
      "hide_game_info" => [ "1", { hide_game_info: false }, "0" ], "hide_table_info" => [ "1", { hide_table_info: false }, "0" ],
      "hide_host_state" => [ "1", { hide_host_state: false }, "0" ]
    }.each do |field, (submitted, newer, stored)|
      context "when another judge saves a newer #{field}" do
        before do
          after_save.call { Game.where(id: game.id).update_all(newer) }
          autosave.call("game", field, submitted)
        end

        it "is the newer one" do
          expect(sent).to eq([ game_message.call(field, stored) ])
        end
      end
    end

    %w[competition_id stage_id].each do |field|
      context "when another judge picks another competition after #{field} is saved" do
        let(:picked) { create(:competition, :round, parent: competition, name: "Полуфинал") }

        before do
          after_save.call { Game.where(id: game.id).update_all(competition_id: other_competition.id) }
          autosave.call("game", field, picked.id.to_s)
        end

        it "is the name of the newer one" do
          expect(sent).to eq([ game_message.call("competition", "Кубок Весны") ])
        end
      end
    end

    context "when the stage is left blank" do
      before { autosave.call("game", "stage_id", "") }

      it "is the name of the competition the game keeps" do
        expect(sent).to eq([ game_message.call("competition", competition.name) ])
      end
    end

    {
      "game_number" => [ "07", "7" ], "games_total" => [ "", "" ], "table_number" => [ "", "" ], "judge" => [ nil, "" ],
      "hide_game_info" => [ true, "1" ], "hide_table_info" => [ false, "0" ], "hide_host_state" => [ "true", "1" ]
    }.each do |field, (submitted, shown)|
      context "when #{field} is submitted as #{submitted.inspect}" do
        before { autosave.call("game", field, submitted) }

        it "has the form the overlay reads" do
          expect(sent).to eq([ game_message.call(field, shown) ])
        end
      end
    end

    context "when a field is saved as it already was" do
      before { autosave.call("game", "judge", "Судья") }

      it "still goes out" do
        expect(sent).to eq([ game_message.call("judge", "Судья") ])
      end
    end

    context "when the player's name is typed with spaces around it" do
      before { autosave.call("participation", "player_name", "  Новенький  ") }

      it "is the name of the created player" do
        expect(sent).to eq([ seat_message.call("player_name", "Новенький") ])
      end
    end

    context "when the role is cleared" do
      let(:participation) { create(:game_participation, game:, player:, seat: 1, role_code: role.code) }

      before { autosave.call("participation", "role_code", "") }

      it "is no role" do
        expect(sent).to eq([ seat_message.call("role_code", nil) ])
      end
    end

    context "when another judge saves a newer status" do
      before do
        after_save.call { GameParticipation.where(id: participation.id).update_all(status: "banned") }
        autosave.call("participation", "status", "voted_out")
      end

      it "is the newer one" do
        expect(sent).to eq([ seat_message.call("status", "banned") ])
      end
    end

    context "when another judge saves a newer role" do
      before do
        after_save.call { GameParticipation.where(id: participation.id).update_all(role_code: nil) }
        autosave.call("participation", "role_code", role.code)
      end

      it "is the newer one" do
        expect(sent).to eq([ seat_message.call("role_code", nil) ])
      end
    end

    context "when another judge seats another player" do
      before do
        after_save.call { GameParticipation.where(id: participation.id).update_all(player_id: other_player.id) }
        autosave.call("participation", "player_name", "Новенький")
      end

      it "is the name of the player who stays" do
        expect(sent).to eq([ seat_message.call("player_name", "Соседний Игрок") ])
      end
    end

    # A save that changes nothing leaves the seat it has read in the request's query cache, and another connection's
    # write does not clear it: the raw connection stands for that here.
    context "when another judge changes a status this save left as it was" do
      before do
        after_save.call do
          Game.connection.raw_connection.execute("UPDATE game_participations SET status = 2 WHERE id = #{participation.id}")
        end
        autosave.call("participation", "status", "alive")
      end

      it "is the newer one" do
        expect(sent).to eq([ seat_message.call("status", "voted_out") ])
      end
    end

    context "when the seat's number comes as text" do
      before do
        patch autosave_judge_protocol_path(game), params: { scope: "participation", field: "status", value: "banned", seat: "1" }, as: :json
      end

      it "goes out with the number" do
        expect(sent).to eq([ seat_message.call("status", "banned") ])
      end
    end

    context "when the seat is emptied" do
      before { autosave.call("participation", "player_name", " ") }

      it "is a blank name, once" do
        expect(sent).to eq([ seat_message.call("player_name", "") ])
      end
    end

    context "when another judge empties the seat" do
      before do
        after_save.call { GameParticipation.where(id: participation.id).delete_all }
        autosave.call("participation", field, value)
      end

      context "with a player being seated on it" do
        let(:field) { "player_name" }
        let(:value) { "Новенький" }

        it "is a blank name" do
          expect(sent).to eq([ seat_message.call("player_name", "") ])
        end
      end

      context "with its status being saved" do
        let(:field) { "status" }
        let(:value) { "voted_out" }

        it "is a blank name too" do
          expect(sent).to eq([ seat_message.call("player_name", "") ])
        end
      end
    end

    # The blank name clears the tile of the player who left: the new one comes with a role and a status of their own.
    context "when another judge seats a player on the seat this one empties" do
      let(:hide_roles) { false }

      before do
        game.update!(hide_roles:)
        after_save.call do
          create(:game_participation, game:, player: other_player, seat: 1, role_code: role.code, status: "voted_out", best_move_seats: [ 2, 3 ])
        end
        autosave.call("participation", "player_name", "")
      end

      it "is a blank name, then all of the new player's tile" do
        expect(sent).to eq([
          seat_message.call("player_name", ""), seat_message.call("player_name", "Соседний Игрок"),
          seat_message.call("role_code", role.code), seat_message.call("status", "voted_out"), seat_message.call("best_move_seats", [ 2, 3 ])
        ])
      end

      context "with hidden roles" do
        let(:hide_roles) { true }

        it "leaves the role out" do
          expect(sent.pluck(:field)).to eq(%w[player_name player_name status best_move_seats])
        end
      end
    end
  end

  # The Save button stores the whole form: the game's own fields go out like the autosaved ones, if the save changed them.
  describe "the game's fields a saved form sends" do
    let_it_be(:stage) { create(:competition, :round, parent: competition, name: "Финал") }

    let(:game) { create(:game, game_number: 6, games_total: 9, table_number: 2, judge: "Судья", competition:, hide_roles: true) }
    let(:sent) { [] }
    let(:game_message) { ->(field, value) { { scope: "game", field:, value: } } }
    let(:seats) { { "1" => { player_name: player.name, role_code: "don_broadcast" } } }
    let(:save_form) do
      lambda do |**fields|
        stored = { game_number: 6, games_total: 9, table_number: 2, judge: "Судья", competition_id: competition.id, hide_roles: "1" }
        patch judge_protocol_path(game), params: { game: { **stored, **fields }, participations: seats }
      end
    end

    before do
      create(:game_participation, game:, player:, seat: 1, role_code: role.code)
      allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| sent << payload }
    end

    {
      "game_number" => "7", "games_total" => "10", "table_number" => "3", "judge" => "Другой ведущий",
      "hide_game_info" => "1", "hide_table_info" => "1", "hide_host_state" => "1"
    }.each do |field, value|
      context "when the form changes #{field}" do
        before { save_form.call(field.to_sym => value) }

        it "is that field alone" do
          expect(sent).to eq([ game_message.call(field, value) ])
        end
      end
    end

    context "when the form picks a stage" do
      before { save_form.call(stage_id: stage.id) }

      it "is the name of the stage" do
        expect(sent).to eq([ game_message.call("competition", "Финал") ])
      end
    end

    context "when the form adds a stage" do
      before { save_form.call(new_stage_name: "Полуфинал") }

      it "is the name of the new stage" do
        expect(sent).to eq([ game_message.call("competition", "Полуфинал") ])
      end
    end

    context "when the form changes what the overlay does not show" do
      before { save_form.call(name: "Финал вечера", played_on: "2026-12-01") }

      it "is nothing" do
        expect(sent).to be_empty
      end

      it "saves the fields" do
        expect(game.reload).to have_attributes(name: "Финал вечера", played_on: Date.new(2026, 12, 1))
      end
    end

    context "when the form changes nothing" do
      before { save_form.call }

      it "is nothing" do
        expect(sent).to be_empty
      end
    end

    # The game is written before its seats, and rolled back with them.
    context "when a seat fails to save" do
      let(:seats) { { "1" => { player_name: player.name, role_code: "don_broadcast", minus: "-1" } } }

      before { save_form.call(judge: "Другой ведущий") }

      it "refuses the form" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "is nothing" do
        expect(sent).to be_empty
      end
    end

    context "when another judge saves a newer value" do
      before do
        allow(SaveGameProtocolService).to receive(:call).and_wrap_original do |save, **args|
          save.call(**args).tap { Game.where(id: game.id).update_all(judge: "Второй") }
        end
        save_form.call(judge: "Первый")
      end

      it "is the newer one" do
        expect(sent).to eq([ game_message.call("judge", "Второй") ])
      end
    end

    context "when the form also shows the roles and changes a seat" do
      let(:seats) { { "1" => { player_name: player.name, role_code: "don_broadcast", status: "voted_out" } } }

      before { save_form.call(hide_roles: "0", judge: "Другой ведущий") }

      it "comes after the roles and before the seat" do
        expect(sent.pluck(:field)).to eq([ "hide_roles", "role_code", nil, "judge", "status" ])
      end
    end
  end

  # The overlay switches OBS scenes on the phase; a result set or cleared on the paper form moves it too. The judges'
  # pages watching the live protocol read the journal again, since it says whether the game is finished.
  describe "the phase for the overlay and the signal for the live protocol pages" do
    let(:game) { create(:game, game_number: 3, competition:, result: initial_result) }
    let(:initial_result) { "in_progress" }
    let(:phase_message) { ->(phase) { { scope: "phase", phase: } } }
    let(:any_phase) { hash_including(scope: "phase") }
    let(:journal_signal) { ->(finished, finishes_count) { { scope: "journal", finished:, finishes_count: } } }
    let(:autosave) { ->(field, value) { patch autosave_judge_protocol_path(game), params: { scope: "game", field:, value: }, as: :json } }
    let(:save_form) do
      lambda do |result|
        patch judge_protocol_path(game), params: {
          game: { game_number: game.game_number, competition_id: competition.id, result: }.compact,
          participations: { "1" => { player_name: player.name, role_code: "don_broadcast" } }
        }
      end
    end

    context "when autosave finishes a running game" do
      it "broadcasts the finished phase" do
        expect { autosave.call("result", "draw") }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(phase_message.call("finished"))
      end

      it "tells the live protocol pages to read the journal again" do
        expect { autosave.call("result", "draw") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(true, 1)).once
      end
    end

    context "when autosave reopens a finished game" do
      let(:initial_result) { "draw" }

      before { create(:game_protocol_event, game:, position: 1, kind: "deal", phase: "deal", day_number: 0) }

      it "broadcasts the phase replayed from the journal" do
        expect { autosave.call("result", "in_progress") }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(phase_message.call("deal"))
      end

      it "tells the live protocol pages to read the journal again" do
        expect { autosave.call("result", "in_progress") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(false, 0)).once
      end
    end

    context "when autosave corrects the result of a finished game" do
      let(:initial_result) { "draw" }

      it "broadcasts no phase" do
        expect { autosave.call("result", "mafia_victory") }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(any_phase)
      end

      it "tells the live protocol pages nothing" do
        expect { autosave.call("result", "mafia_victory") }.not_to have_broadcasted_to(game).from_channel(LiveProtocolChannel)
      end
    end

    context "when autosave changes another field" do
      it "broadcasts no phase" do
        expect { autosave.call("judge", "Другой") }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(any_phase)
      end

      it "tells the live protocol pages nothing" do
        expect { autosave.call("judge", "Другой") }.not_to have_broadcasted_to(game).from_channel(LiveProtocolChannel)
      end
    end

    context "when the form finishes a running game" do
      it "broadcasts the finished phase" do
        expect { save_form.call("peace_victory") }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(phase_message.call("finished"))
      end

      it "tells the live protocol pages to read the journal again" do
        expect { save_form.call("peace_victory") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(true, 1)).once
      end
    end

    context "when the form corrects the result of a finished game" do
      let(:initial_result) { "draw" }

      it "broadcasts no phase" do
        expect { save_form.call("mafia_victory") }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(any_phase)
      end

      it "tells the live protocol pages nothing" do
        expect { save_form.call("mafia_victory") }.not_to have_broadcasted_to(game).from_channel(LiveProtocolChannel)
      end
    end

    context "when the form saves a running game without a result" do
      it "broadcasts no phase" do
        expect { save_form.call(nil) }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(any_phase)
      end

      it "tells the live protocol pages nothing" do
        expect { save_form.call(nil) }.not_to have_broadcasted_to(game).from_channel(LiveProtocolChannel)
      end
    end

    context "when the form reopens a finished game" do
      let(:initial_result) { "draw" }

      before { create(:game_protocol_event, game:, position: 1, kind: "deal", phase: "deal", day_number: 0) }

      it "broadcasts the phase replayed from the journal" do
        expect { save_form.call("in_progress") }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(phase_message.call("deal"))
      end

      it "tells the live protocol pages to read the journal again" do
        expect { save_form.call("in_progress") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(false, 0)).once
      end
    end

    context "when the form fails to save" do
      let(:save_invalid_form) do
        -> { patch judge_protocol_path(game), params: { game: { game_number: nil, competition_id: competition.id, result: "draw" }, participations: {} } }
      end

      it "broadcasts no phase" do
        expect { save_invalid_form.call }.not_to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(any_phase)
      end

      it "tells the live protocol pages nothing" do
        expect { save_invalid_form.call }.not_to have_broadcasted_to(game).from_channel(LiveProtocolChannel)
      end
    end
  end
end
