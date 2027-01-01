# frozen_string_literal: true

require "rails_helper"

# The overlay follows the admin's edits of a seat as it follows the protocol form's.
RSpec.describe "Avo game participation broadcasts" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:role_peace) { create(:role, code: "peace", name: "Мирный") }
  let_it_be(:role_don) { create(:role, code: "don", name: "Дон") }
  let_it_be(:player) { create(:player, name: "Алиса") }
  let_it_be(:new_player) { create(:player, name: "Борис") }

  let(:game) { create(:game, hide_roles:) }
  let(:hide_roles) { false }
  let(:participation) do
    create(:game_participation, game:, player:, seat: 3, role_code: "peace", status: "voted_out", best_move_seats: [ 1, 2 ])
  end
  let(:participation_path) { "/avo/resources/game_participations/#{participation.id}" }
  let(:save_participation) { ->(attrs) { patch participation_path, params: { game_participation: attrs } } }
  let(:sent) { [] }
  let(:seat_message) do
    ->(seat, field, value, target = game) { [ target, { scope: "participation", seat:, field:, value: } ] }
  end
  let(:public_details) do
    lambda do |seat, target = game|
      [ seat_message.call(seat, "player_name", "Алиса", target), seat_message.call(seat, "status", "voted_out", target),
        seat_message.call(seat, "best_move_seats", [ 1, 2 ], target) ]
    end
  end

  before do
    sign_in admin
    participation
    allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] }
  end

  context "when the admin changes the role" do
    context "with public roles" do
      before { save_participation.call(role_code: "don") }

      it "returns to the admin's page" do
        expect(response).to have_http_status(:found)
      end

      it "sends the role only" do
        expect(sent).to eq([ seat_message.call(3, "role_code", "don") ])
      end
    end

    context "with the role cleared" do
      before { save_participation.call(role_code: "") }

      it "sends no role for the seat" do
        expect(sent).to eq([ seat_message.call(3, "role_code", nil) ])
      end
    end

    context "with hidden roles in a running game" do
      let(:hide_roles) { true }

      before { save_participation.call(role_code: "don") }

      it "saves the role" do
        expect(participation.reload.role_code).to eq("don")
      end

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end

    context "with hidden roles in a finished game" do
      let(:game) { create(:game, hide_roles: true, result: "draw") }

      before { save_participation.call(role_code: "don") }

      it "sends the role" do
        expect(sent).to eq([ seat_message.call(3, "role_code", "don") ])
      end
    end

    context "when a judge hides the roles while the admin's save is on its way" do
      before do
        allow_any_instance_of(Avo::Resources::GameParticipation).to receive(:find_record).and_wrap_original do |find, *args, **options|
          find.call(*args, **options).tap do |record|
            record.game
            Game.where(id: game.id).update_all(hide_roles: true)
          end
        end
        save_participation.call(role_code: "don")
      end

      it "saves the role" do
        expect(participation.reload.role_code).to eq("don")
      end

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end
  end

  context "when the night block names the seat" do
    before do
      create(:game_protocol_event, game:, position: 1, kind: "shot", phase: "night", day_number: 0, target_seats: [ 3 ])
      create(:game_protocol_event, game:, position: 2, kind: "don_check", phase: "night", day_number: 0, target_seats: [ 3 ],
                                   metadata: { "result" => "not_sheriff" })
      sent.clear
    end

    context "with the role changed" do
      before { save_participation.call(role_code: "don") }

      it "sends the shots and the checks with the new team after the role" do
        expect(sent).to eq([
          seat_message.call(3, "role_code", "don"),
          [ game, { scope: "shots", shots: [ { night: 1, target_seat: 3, team: "black" } ] } ],
          [ game, { scope: "checks", checks: [ { night: 1, kind: "don", target_seat: 3, result: "not_sheriff", team: "black" } ] } ]
        ])
      end
    end

    context "with the role changed while roles are hidden" do
      let(:hide_roles) { true }

      before { save_participation.call(role_code: "don") }

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end

    context "with only the player changed" do
      before { save_participation.call(player_id: new_player.id) }

      it "sends the name only" do
        expect(sent).to eq([ seat_message.call(3, "player_name", "Борис") ])
      end
    end

    context "with the participation deleted" do
      before { delete participation_path }

      it "sends them without the team" do
        expect(sent).to eq([
          seat_message.call(3, "player_name", ""),
          [ game, { scope: "shots", shots: [ { night: 1, target_seat: 3, team: nil } ] } ],
          [ game, { scope: "checks", checks: [ { night: 1, kind: "don", target_seat: 3, result: "not_sheriff", team: nil } ] } ]
        ])
      end
    end

    context "with the role of another seat changed" do
      let(:other) { create(:game_participation, game:, seat: 4, role_code: "peace") }

      before { patch "/avo/resources/game_participations/#{other.id}", params: { game_participation: { role_code: "don" } } }

      it "sends that role only" do
        expect(sent).to eq([ seat_message.call(4, "role_code", "don") ])
      end
    end
  end

  context "when only a check names the seat" do
    before do
      create(:game_protocol_event, game:, position: 1, kind: "don_check", phase: "night", day_number: 0, target_seats: [ 3 ],
                                   metadata: { "result" => "not_sheriff" })
      save_participation.call(role_code: "don")
    end

    it "sends the checks without the shots" do
      expect(sent).to eq([
        seat_message.call(3, "role_code", "don"),
        [ game, { scope: "checks", checks: [ { night: 1, kind: "don", target_seat: 3, result: "not_sheriff", team: "black" } ] } ]
      ])
    end
  end

  context "when the admin edits what the overlay does not show" do
    before { save_participation.call(notes: "Фол за столом", plus: "0.5", role_code: "peace", seat: "3", player_id: player.id) }

    it "saves it" do
      expect(participation.reload.notes).to eq("Фол за столом")
    end

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the save fails validation" do
    before { save_participation.call(role_code: "don", seat: "11") }

    it "shows the form again" do
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the admin moves the player to another seat" do
    context "with public roles" do
      before { save_participation.call(seat: "5") }

      it "clears the old seat and fills the new one" do
        expect(sent).to contain_exactly(
          seat_message.call(3, "player_name", ""), *public_details.call(5), seat_message.call(5, "role_code", "peace")
        )
      end
    end

    context "with hidden roles" do
      let(:hide_roles) { true }

      before { save_participation.call(seat: "5") }

      it "keeps the role back" do
        expect(sent).to contain_exactly(seat_message.call(3, "player_name", ""), *public_details.call(5))
      end
    end

    context "with the seat cleared" do
      before { save_participation.call(seat: "") }

      it "clears the old seat only" do
        expect(sent).to eq([ seat_message.call(3, "player_name", "") ])
      end
    end
  end

  context "when the admin moves the participation to another game" do
    let(:other_game) { create(:game, hide_roles: true) }

    before { save_participation.call(game_id: other_game.id) }

    it "clears the seat in the old game and fills it in the new one, by each game's role setting" do
      expect(sent).to contain_exactly(seat_message.call(3, "player_name", ""), *public_details.call(3, other_game))
    end
  end

  context "when the admin adds a participation" do
    let(:add_participation) do
      ->(attrs) { post "/avo/resources/game_participations", params: { game_participation: { game_id: game.id, player_id: new_player.id, **attrs } } }
    end

    context "with a seat" do
      before { add_participation.call(seat: "7", role_code: "don") }

      it "returns to the admin's page" do
        expect(response).to have_http_status(:found)
      end

      it "fills the seat" do
        expect(sent).to contain_exactly(
          seat_message.call(7, "player_name", "Борис"), seat_message.call(7, "role_code", "don"),
          seat_message.call(7, "status", "alive"), seat_message.call(7, "best_move_seats", nil)
        )
      end
    end

    context "without a seat" do
      before { add_participation.call(role_code: "don") }

      it "saves it" do
        expect(game.game_participations.exists?(player: new_player)).to be(true)
      end

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end

    context "with a taken seat" do
      before { add_participation.call(seat: "3") }

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end
  end

  context "when the admin deletes the participation" do
    context "with a successful delete" do
      before { delete participation_path }

      it "returns to the admin's page" do
        expect(response).to have_http_status(:found)
      end

      it "deletes it" do
        expect(GameParticipation.exists?(participation.id)).to be(false)
      end

      it "clears the seat" do
        expect(sent).to eq([ seat_message.call(3, "player_name", "") ])
      end
    end

    context "with a delete that fails" do
      before do
        allow_any_instance_of(GameParticipation).to receive(:destroy).and_raise(ActiveRecord::RecordNotDestroyed.new("refused"))
        delete participation_path, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
      end

      it "sends nothing" do
        expect(sent).to be_empty
      end
    end
  end

  # The participation panels on the pages of a game, a player and a role attach and detach through Avo's own controller.
  context "when the admin uses a participations panel" do
    context "to attach the participation to another game" do
      let(:other_game) { create(:game) }

      before { post "/avo/resources/games/#{other_game.slug}/game_participations", params: { fields: { related_id: participation.id } } }

      it "clears the seat in the old game and fills it in the new one" do
        expect(sent).to contain_exactly(
          seat_message.call(3, "player_name", ""), *public_details.call(3, other_game), seat_message.call(3, "role_code", "peace", other_game)
        )
      end
    end

    context "to detach the participation from its game" do
      before { delete "/avo/resources/games/#{game.slug}/game_participations/#{participation.id}" }

      it "deletes it" do
        expect(GameParticipation.exists?(participation.id)).to be(false)
      end

      it "clears the seat" do
        expect(sent).to eq([ seat_message.call(3, "player_name", "") ])
      end
    end

    context "to attach the participation to another player" do
      before { post "/avo/resources/players/#{new_player.slug}/game_participations", params: { fields: { related_id: participation.id } } }

      it "sends the new name" do
        expect(sent).to eq([ seat_message.call(3, "player_name", "Борис") ])
      end
    end

    context "to attach the participation to another role" do
      before { post "/avo/resources/roles/don/game_participations", params: { fields: { related_id: participation.id } } }

      it "sends the new role" do
        expect(sent).to eq([ seat_message.call(3, "role_code", "don") ])
      end
    end

    context "to detach the participation from its role" do
      before { delete "/avo/resources/roles/peace/game_participations/#{participation.id}" }

      it "clears the role" do
        expect(participation.reload.role_code).to be_nil
      end

      it "sends no role for the seat" do
        expect(sent).to eq([ seat_message.call(3, "role_code", nil) ])
      end
    end
  end
end
