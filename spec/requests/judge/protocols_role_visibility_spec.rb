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
