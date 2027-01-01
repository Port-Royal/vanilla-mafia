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

  # The overlay switches OBS scenes on the phase; a result set or cleared on the paper form moves it too. The judges'
  # pages watching the live protocol read the journal again, since it says whether the game is finished.
  describe "the phase for the overlay and the signal for the live protocol pages" do
    let(:game) { create(:game, game_number: 3, competition:, result: initial_result) }
    let(:initial_result) { "in_progress" }
    let(:phase_message) { ->(phase) { { scope: "phase", phase: } } }
    let(:any_phase) { hash_including(scope: "phase") }
    let(:journal_signal) { ->(finished) { { scope: "journal", finished: } } }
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
        expect { autosave.call("result", "draw") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(true)).once
      end
    end

    context "when autosave reopens a finished game" do
      let(:initial_result) { "draw" }

      before { create(:game_protocol_event, game:, position: 1, kind: "deal", phase: "deal", day_number: 0) }

      it "broadcasts the phase replayed from the journal" do
        expect { autosave.call("result", "in_progress") }.to have_broadcasted_to(game).from_channel(GameProtocolChannel).with(phase_message.call("deal"))
      end

      it "tells the live protocol pages to read the journal again" do
        expect { autosave.call("result", "in_progress") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(false)).once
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
        expect { save_form.call("peace_victory") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(true)).once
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
        expect { save_form.call("in_progress") }.to have_broadcasted_to(game).from_channel(LiveProtocolChannel).with(journal_signal.call(false)).once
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
