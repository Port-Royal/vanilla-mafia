require "rails_helper"

RSpec.describe GameOverlayState do
  let_it_be(:don) { create(:role, code: "don") }
  let_it_be(:peace) { create(:role, code: "peace") }
  let_it_be(:competition) { create(:competition, name: "Кубок") }
  let_it_be(:game) { create(:game, competition:, game_number: 1, games_total: 5, table_number: 1, judge: "Судья") }
  let_it_be(:player) { create(:player, name: "Первый") }
  let_it_be(:seated) { create(:game_participation, game:, player:, seat: 1, role_code: "peace", best_move_seats: [ 2 ]) }
  let_it_be(:unseated) { create(:game_participation, game:, seat: nil, role_code: "peace") }
  let_it_be(:host_state) { create(:game_host_state, game:, phase: "day", speaker_seat: 1) }

  let(:version) { -> { described_class.new(Game.find(game.id)).version } }

  describe "reading the state" do
    let(:queries) { [] }
    let(:count_query) { ->(*, payload) { queries << payload[:sql] unless payload[:cached] || payload[:name] == "SCHEMA" } }
    let(:queries_to_read) do
      lambda do
        queries.clear
        ActiveSupport::Notifications.subscribed(count_query, "sql.active_record") { version.call }
        queries.size
      end
    end

    before { player.update!(photo: build(:player, :with_photo).photo.blob) }

    it "takes no more queries for more players" do
      expect { create(:game_participation, game:, seat: 5, role_code: "peace", player: create(:player, :with_photo)) }
        .not_to change(&queries_to_read)
    end
  end

  describe "#version" do
    it "stays the same while nothing changes" do
      expect(version.call).to eq(version.call)
    end

    {
      "the table number" => -> { game.update!(table_number: 2) },
      "the game number" => -> { game.update!(game_number: 2) },
      "the number of games" => -> { game.update!(games_total: 6) },
      "the judge" => -> { game.update!(judge: "Другой") },
      "the competition" => -> { game.update!(competition: create(:competition, name: "Другой кубок")) },
      "the competition's name" => -> { competition.update!(name: "Переименованный") },
      "the result" => -> { game.update!(result: "draw") },
      "hide_roles" => -> { game.update!(hide_roles: true) },
      "hide_game_info" => -> { game.update!(hide_game_info: true) },
      "hide_table_info" => -> { game.update!(hide_table_info: true) },
      "hide_host_state" => -> { game.update!(hide_host_state: true) },
      "a player's name" => -> { player.update!(name: "Переименованный") },
      "a player's photo" => -> { player.update!(photo: build(:player, :with_photo).photo.blob) },
      "a player's seat" => -> { seated.update!(seat: 3) },
      "a role" => -> { seated.update!(role_code: "don") },
      "a status" => -> { seated.update!(status: "voted_out") },
      "a best move" => -> { seated.update!(best_move_seats: [ 3 ]) },
      "the phase" => -> { create(:game_protocol_event, game:, kind: "note", phase: "day", day_number: 1) }
    }.each do |what, change|
      it "follows #{what}" do
        expect { instance_exec(&change) }.to change(&version)
      end
    end

    it "is a digest, not the state itself" do
      expect(version.call).to match(/\A\h{64}\z/)
    end

    # The journal already stands in the phase of the new event, so the phase stays and only the list changes.
    {
      "the nominees" => { kind: "nominate", phase: "day", actor_seat: 2, target_seats: [ 1 ] },
      "the fouls" => { kind: "foul", phase: "day", target_seats: [ 1 ] },
      "the shots" => { kind: "shot", phase: "night", target_seats: [ 1 ] },
      "the checks" => { kind: "don_check", phase: "night", target_seats: [ 1 ], metadata: { "result" => "sheriff" } }
    }.each do |what, event|
      context "when the journal changes #{what} within a phase" do
        before { create(:game_protocol_event, game:, kind: "note", phase: event[:phase]) }

        it "follows them" do
          expect { create(:game_protocol_event, game:, **event) }.to change(&version)
        end
      end
    end

    context "when no role is given yet" do
      before { seated.update!(role_code: nil) }

      it "still follows hide_roles" do
        expect { game.update!(hide_roles: true) }.to change(&version)
      end
    end

    context "with what the overlay does not show" do
      {
        "the game's name" => -> { game.update!(name: "Финал") },
        "the competition's other fields" => -> { competition.update!(updated_at: 1.minute.from_now) },
        "a player's other fields" => -> { player.update!(position: 99) },
        "the judge's notes on a player" => -> { seated.update!(notes: "Заметка") },
        "a player without a seat" => -> { unseated.update!(role_code: "don", status: "voted_out") }
      }.each do |what, change|
        it "ignores #{what}" do
          expect { instance_exec(&change) }.not_to change(&version)
        end
      end
    end

    # MafHost repeats its state every 30 s: a page must not reload for that.
    it "ignores the host state, which the page gets beside the version" do
      expect { host_state.update!(phase: "pause", speaker_seat: nil, received_at: 1.minute.from_now) }.not_to change(&version)
    end

    # Anyone may ask for the version while the game runs, and could try out every role against a digest holding them.
    context "when roles are hidden" do
      before do
        game.update!(hide_roles: true)
        create(:game_protocol_event, game:, kind: "shot", phase: "night", target_seats: [ 1 ])
      end

      it "ignores a role" do
        expect { seated.update!(role_code: "don") }.not_to change(&version)
      end

      it "ignores a check" do
        expect { create(:game_protocol_event, game:, kind: "don_check", phase: "night", target_seats: [ 1 ], metadata: { "result" => "sheriff" }) }
          .not_to change(&version)
      end

      it "still follows a status" do
        expect { seated.update!(status: "voted_out") }.to change(&version)
      end
    end
  end

  describe "#host_state" do
    subject(:payload) { described_class.new(Game.find(shown_game.id)).host_state }

    before { freeze_time }

    context "with a state the host reported" do
      let(:shown_game) { game }

      before { host_state.update!(received_at: 5.seconds.ago) }

      it "is what viewers get, with its age" do
        expect(payload).to eq(phase: "day", timer: nil, speaker_seat: 1, age_ms: 5000)
      end
    end

    context "without one" do
      let(:shown_game) { create(:game) }

      it { is_expected.to eq({}) }
    end
  end
end
