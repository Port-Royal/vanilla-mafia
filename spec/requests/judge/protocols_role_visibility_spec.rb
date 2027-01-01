require "rails_helper"

RSpec.describe "Judge::Protocols role visibility broadcasts" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:role_don) { create(:role, code: "don", name: "Дон") }
  let_it_be(:role_peace) { create(:role, code: "peace", name: "Мирный") }

  let(:game) { create(:game, hide_roles:) }
  let!(:participation) { create(:game_participation, game:, seat: 3, role_code: "peace") }
  let(:sent) { [] }
  let(:role_message) { { scope: "participation", seat: 3, field: "role_code", value: "don" } }
  let(:autosave) { ->(attrs) { patch autosave_judge_protocol_path(game), params: attrs, as: :json } }

  before do
    sign_in admin
    allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| sent << payload.to_h.symbolize_keys }
  end

  context "when roles are hidden in a running game" do
    let(:hide_roles) { true }

    context "when the judge changes a role" do
      before { autosave.call(scope: "participation", seat: 3, field: "role_code", value: "don") }

      it "saves the role" do
        expect(participation.reload.role_code).to eq("don")
      end

      it "broadcasts nothing" do
        expect(sent).to be_empty
      end
    end

    context "when the judge changes another participation field" do
      before { autosave.call(scope: "participation", seat: 3, field: "status", value: "voted_out") }

      it "still broadcasts it" do
        expect(sent).to eq([ { scope: "participation", field: "status", value: "voted_out", seat: 3 } ])
      end
    end

    context "when the judge switches hiding off" do
      before do
        create(:game_protocol_event, game:, kind: "sheriff_check", phase: "night", day_number: 0, target_seats: [ 3 ], metadata: { "result" => "red" })
        autosave.call(scope: "game", field: "hide_roles", value: "0")
      end

      it "sends the setting, then the roles, then the checks gathered so far" do
        expect(sent).to eq([
          { scope: "game", field: "hide_roles", value: "0" },
          { scope: "participation", seat: 3, field: "role_code", value: "peace" },
          { scope: "checks", checks: [ { night: 1, kind: "sheriff", target_seat: 3, result: "red", team: "red" } ] }
        ])
      end
    end

    context "when the game finishes through autosave" do
      before { autosave.call(scope: "game", field: "result", value: "draw") }

      it "sends the roles" do
        expect(sent).to include(scope: "participation", seat: 3, field: "role_code", value: "peace")
      end
    end

    context "when an autosave is rejected" do
      before { autosave.call(scope: "game", field: "result", value: "invalid") }

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end

    context "when the game finishes through the form" do
      before do
        patch judge_protocol_path(game), params: {
          game: { game_number: game.game_number, competition_id: game.competition_id, result: "draw" },
          participations: { "3" => { player_name: participation.player.name, role_code: "peace" } }
        }
      end

      it "sends the roles" do
        expect(sent).to include(scope: "participation", seat: 3, field: "role_code", value: "peace")
      end
    end

    context "when the form saves without revealing" do
      before do
        patch judge_protocol_path(game), params: {
          game: { game_number: game.game_number, competition_id: game.competition_id },
          participations: { "3" => { player_name: participation.player.name, role_code: "don" } }
        }
      end

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end
  end

  context "when roles are public" do
    let(:hide_roles) { false }

    context "when the judge changes a role" do
      before { autosave.call(scope: "participation", seat: 3, field: "role_code", value: "don") }

      it "broadcasts it once" do
        expect(sent).to eq([ role_message ])
      end
    end

    context "when the form saves" do
      let(:save_form) do
        lambda do |participations, game_attrs = {}|
          patch judge_protocol_path(game), params: {
            game: { game_number: game.game_number, competition_id: game.competition_id }.merge(game_attrs), participations:
          }
        end
      end
      let(:seat_params) { { player_name: participation.player.name, role_code: "peace" } }

      context "with a changed role" do
        before { save_form.call({ "3" => seat_params.merge(role_code: "don") }) }

        it "sends it once" do
          expect(sent).to eq([ role_message ])
        end
      end

      context "with a changed role of a player shot at night" do
        before do
          create(:game_protocol_event, game:, kind: "shot", phase: "night", day_number: 0, target_seats: [ 3 ])
          save_form.call({ "3" => seat_params.merge(role_code: "don") })
        end

        it "sends the role, then the shot with the new team" do
          expect(sent).to eq([ role_message, { scope: "shots", shots: [ { night: 1, target_seat: 3, team: "black" } ] } ])
        end
      end

      context "with the seats as they are" do
        before { save_form.call({ "3" => seat_params }) }

        it "sends nothing" do
          expect(sent).to be_empty
        end
      end

      context "with another player and role on the seat" do
        before { save_form.call({ "3" => { player_name: "Новичок", role_code: "don" } }) }

        it "sends the name with the role" do
          expect(sent).to eq([ { scope: "participation", seat: 3, field: "player_name", value: "Новичок" }, role_message ])
        end
      end

      context "with a player on a free seat" do
        before { save_form.call({ "3" => seat_params, "4" => { player_name: "Новичок", role_code: "don" } }) }

        it "sends the whole seat" do
          expect(sent).to eq([
            { scope: "participation", seat: 4, field: "player_name", value: "Новичок" },
            { scope: "participation", seat: 4, field: "role_code", value: "don" },
            { scope: "participation", seat: 4, field: "status", value: "alive" },
            { scope: "participation", seat: 4, field: "best_move_seats", value: nil }
          ])
        end
      end

      # The form shows a participation saved without a seat on the first free one, and saving writes that seat.
      context "with a player who had no seat" do
        let(:seat_message) { ->(seat, field, value) { { scope: "participation", seat:, field:, value: } } }

        before { create(:game_participation, game:, seat: nil, role_code: "don", player: create(:player, name: "Без места")) }

        it "sends the whole seat once" do
          save_form.call({ "1" => { player_name: "Без места", role_code: "don" }, "3" => seat_params })
          expect(sent).to eq([
            seat_message.call(1, "player_name", "Без места"), seat_message.call(1, "role_code", "don"),
            seat_message.call(1, "status", "alive"), seat_message.call(1, "best_move_seats", nil)
          ])
        end

        it "sends the seat once with the values the same save changed, in the order of the form" do
          save_form.call({ "1" => { player_name: "Новичок", role_code: "peace" }, "3" => seat_params.merge(role_code: "don") })
          expect(sent).to eq([
            seat_message.call(1, "player_name", "Новичок"), seat_message.call(1, "role_code", "peace"),
            seat_message.call(1, "status", "alive"), seat_message.call(1, "best_move_seats", nil), role_message
          ])
        end

        it "empties the seat once when the form clears it" do
          save_form.call({ "1" => { player_name: "" }, "3" => seat_params })
          expect(sent).to eq([ seat_message.call(1, "player_name", "") ])
        end
      end

      context "with the seat cleared" do
        before { save_form.call({ "3" => { player_name: "", role_code: "peace" } }) }

        it "empties the seat" do
          expect(sent).to eq([ { scope: "participation", seat: 3, field: "player_name", value: "" } ])
        end
      end

      context "with a changed role and hiding switched on" do
        before { save_form.call({ "3" => seat_params.merge(role_code: "don") }, { hide_roles: "1" }) }

        it "hides the roles and sends none" do
          expect(sent).to eq([ { scope: "game", field: "hide_roles", value: "1" }, { scope: "checks", checks: [] } ])
        end
      end

      context "with a changed role and a refused game number" do
        before { save_form.call({ "3" => seat_params.merge(role_code: "don") }, { game_number: "" }) }

        it "sends nothing" do
          expect(sent).to be_empty
        end
      end
    end

    context "when the judge switches hiding on" do
      before { autosave.call(scope: "game", field: "hide_roles", value: "1") }

      it "sends the setting and empties the checks" do
        expect(sent).to eq([ { scope: "game", field: "hide_roles", value: "1" }, { scope: "checks", checks: [] } ])
      end
    end

    context "when a finished game is reopened with hiding on" do
      let(:game) { create(:game, hide_roles: true, result: "draw") }

      before { autosave.call(scope: "game", field: "result", value: "in_progress") }

      it "tells the overlay to hide roles, then empties the checks" do
        expect(sent.last(2)).to eq([ { scope: "game", field: "hide_roles", value: "1" }, { scope: "checks", checks: [] } ])
      end

      it "addresses the message to this game" do
        expect(GameProtocolChannel).to have_received(:broadcast_to).with(game, { scope: "checks", checks: [] })
      end
    end
  end

  # Another request saves the game after this one has loaded it: what goes out follows the stored values.
  context "when another request changes the game meanwhile" do
    let(:hide_roles) { false }
    let(:hide_signal) { [ { scope: "game", field: "hide_roles", value: "1" }, { scope: "checks", checks: [] } ] }
    let(:meanwhile) do
      lambda do |service, changes|
        allow(service).to receive(:call).and_wrap_original do |save, **args|
          Game.where(id: game.id).update_all(changes)
          save.call(**args)
        end
      end
    end

    context "when it hides the roles while autosave sets the game back in progress" do
      let(:game) { create(:game, hide_roles:, result: "draw") }

      before do
        meanwhile.call(AutosaveGameProtocolService, { hide_roles: true })
        autosave.call(scope: "game", field: "result", value: "in_progress")
      end

      it "tells the overlay to hide the roles" do
        expect(sent.last(2)).to eq(hide_signal)
      end
    end

    context "when it sets the game back in progress while autosave hides the roles" do
      let(:game) { create(:game, hide_roles:, result: "draw") }

      before do
        meanwhile.call(AutosaveGameProtocolService, { result: "in_progress" })
        autosave.call(scope: "game", field: "hide_roles", value: "1")
      end

      it "tells the overlay to hide the roles" do
        expect(sent.last(2)).to eq(hide_signal)
      end
    end

    context "when it hides the roles while the form sets the game back in progress" do
      let(:game) { create(:game, hide_roles:, result: "draw") }

      before do
        meanwhile.call(SaveGameProtocolService, { hide_roles: true })
        patch judge_protocol_path(game), params: {
          game: { game_number: game.game_number, competition_id: game.competition_id, result: "in_progress" },
          participations: { "3" => { player_name: participation.player.name, role_code: "peace" } }
        }
      end

      it "tells the overlay to hide the roles" do
        expect(sent.last(2)).to eq(hide_signal)
      end

      it "stays on the form of the running game" do
        expect(response).to redirect_to(edit_judge_protocol_path(game))
      end
    end

    context "when it sets a finished game back in progress while this one corrects the result" do
      let(:hide_roles) { true }
      let(:game) { create(:game, hide_roles:, result: "draw") }
      let(:finish_messages) do
        [
          { scope: "phase", phase: "finished" },
          { scope: "game", field: "hide_roles", value: "0" },
          { scope: "participation", seat: 3, field: "role_code", value: "peace" },
          { scope: "checks", checks: [] }
        ]
      end

      context "with autosave" do
        before do
          meanwhile.call(AutosaveGameProtocolService, { result: "in_progress" })
          autosave.call(scope: "game", field: "result", value: "mafia_victory")
        end

        it "sends the finished phase and the roles" do
          expect(sent).to eq(finish_messages)
        end
      end

      context "with the form" do
        before do
          meanwhile.call(SaveGameProtocolService, { result: "in_progress" })
          patch judge_protocol_path(game), params: {
            game: { game_number: game.game_number, competition_id: game.competition_id, result: "mafia_victory" },
            participations: { "3" => { player_name: participation.player.name, role_code: "peace" } }
          }
        end

        it "sends the finished phase and the roles" do
          expect(sent).to eq(finish_messages)
        end
      end
    end

    context "when it hides the roles while autosave changes a role" do
      before do
        meanwhile.call(AutosaveGameProtocolService, { hide_roles: true })
        autosave.call(scope: "participation", seat: 3, field: "role_code", value: "don")
      end

      it "does not send the role" do
        expect(sent).to be_empty
      end
    end

    context "when it reveals the roles while autosave changes a role" do
      let(:hide_roles) { true }

      before do
        meanwhile.call(AutosaveGameProtocolService, { hide_roles: false })
        autosave.call(scope: "participation", seat: 3, field: "role_code", value: "don")
      end

      it "sends the role" do
        expect(sent).to include(role_message)
      end
    end
  end
end
