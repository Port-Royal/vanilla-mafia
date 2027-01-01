require "rails_helper"

RSpec.describe GameProtocolChannel do
  let_it_be(:competition) { create(:competition, :series) }
  let_it_be(:in_progress_game) { create(:game, competition: competition, result: "in_progress") }
  let_it_be(:finished_game) { create(:game, competition: competition, result: "peace_victory") }

  describe "#subscribed" do
    context "for an in-progress game (public broadcast)" do
      before { stub_connection(current_user: nil) }

      it "subscribes anonymously" do
        subscribe(game_id: in_progress_game.id)

        expect(subscription).to be_confirmed
        expect(subscription).to have_stream_for(in_progress_game)
      end
    end

    context "for a finished game" do
      context "with no user" do
        before { stub_connection(current_user: nil) }

        it "rejects subscription" do
          subscribe(game_id: finished_game.id)

          expect(subscription).to be_rejected
        end

        it "tells the page that the game has finished" do
          subscribe(game_id: finished_game.id)

          expect(transmissions.first).to eq("scope" => "finished")
        end
      end

      context "with a non-judge user" do
        let_it_be(:regular_user) { create(:user) }

        before { stub_connection(current_user: regular_user) }

        it "rejects subscription" do
          subscribe(game_id: finished_game.id)

          expect(subscription).to be_rejected
        end
      end

      context "with a judge user" do
        let_it_be(:judge) { create(:user, :judge) }

        before { stub_connection(current_user: judge) }

        it "subscribes to a stream for the game" do
          subscribe(game_id: finished_game.id)

          expect(subscription).to be_confirmed
          expect(subscription).to have_stream_for(finished_game)
        end
      end
    end

    context "when game_id is missing" do
      before { stub_connection(current_user: nil) }

      it "rejects subscription" do
        subscribe(game_id: nil)

        expect(subscription).to be_rejected
      end
    end

    context "when game is not found" do
      before { stub_connection(current_user: nil) }

      it "rejects subscription" do
        subscribe(game_id: -1)

        expect(subscription).to be_rejected
      end

      it "does not call it finished" do
        subscribe(game_id: -1)

        expect(transmissions).not_to include("scope" => "finished")
      end
    end
  end

  describe "#report_version" do
    let_it_be(:judged_game) { create(:game, competition:, judge: "Первый") }

    before do
      stub_connection(current_user: nil)
      subscribe(game_id: judged_game.id)
      Game.find(judged_game.id).update!(judge: "Второй")
      perform(:report_version)
    end

    it "sends the version of the game as stored now, and no host state when there is none" do
      expect(transmissions.last)
        .to eq("scope" => "version", "version" => GameOverlayState.new(Game.find(judged_game.id)).version, "host_state" => {})
    end

    context "with a host state" do
      let_it_be(:host_state) { create(:game_host_state, game: judged_game, phase: "day", speaker_seat: 3) }

      it "sends what viewers get of it, with its age" do
        expect(transmissions.last["host_state"]).to match("phase" => "day", "timer" => nil, "speaker_seat" => 3, "age_ms" => an_instance_of(Integer))
      end
    end
  end

  # The writer claim and the journal are judge information: they go to LiveProtocolChannel only, never to this
  # channel, which admits anyone while the game is in progress.
  describe "what a public subscriber hears" do
    let_it_be(:token) { create(:api_token, user: create(:user, :judge)) }
    let_it_be(:seat) { create(:game_participation, game: in_progress_game, seat: 2, role_code: nil) }

    let(:sender) { GameWriter::Sender.api(token) }
    let(:note) { { client_id: "public-c1", action_id: "public-a1", kind: "note", phase: "day", day_number: 1, text: "hello" } }
    let(:judge_scopes) { a_hash_including(scope: a_string_matching(/\A(writer|journal)\z/)) }
    let(:judge_information) do
      lambda do
        ProtocolJournalService.new(in_progress_game, sender:).write([ note ])
        ProtocolJournalService.new(in_progress_game, sender:).delete_action("public-a1")
        GameWriterService.new(in_progress_game, GameWriter::Sender.web(token.user, "w1")).claim!(take_over: true)
        GameWriterService.new(in_progress_game, GameWriter::Sender.web(token.user, "w1")).release!
      end
    end

    before do
      stub_connection(current_user: nil)
      subscribe(game_id: in_progress_game.id)
    end

    it "receives no writer and no journal message" do
      expect { judge_information.call }.not_to have_broadcasted_to(in_progress_game).from_channel(described_class).with(judge_scopes)
    end

    it "receives no writer field in any message" do
      expect { judge_information.call }.not_to have_broadcasted_to(in_progress_game).from_channel(described_class).with(a_hash_including(:writer))
    end

    it "receives no journal events in any message" do
      expect { judge_information.call }.not_to have_broadcasted_to(in_progress_game).from_channel(described_class).with(a_hash_including(:events))
    end
  end

  # The host state is what the room sees anyway: the phase, the timer and who speaks. It reaches the overlay over this
  # channel, with nothing of the journal, the roles or the writer.
  describe "what a public subscriber hears of the host state" do
    let_it_be(:token) { create(:api_token, user: create(:user, :judge)) }
    let_it_be(:don) { create(:role, code: "don") }
    let_it_be(:seat) { create(:game_participation, game: in_progress_game, seat: 7, role_code: "don") }

    let(:timer) { { "mode" => "speech", "remaining_ms" => 42_000, "total_ms" => 60_000, "running" => true } }
    let(:report) do
      lambda do
        GameHostStateService.new(in_progress_game, sender: GameWriter::Sender.api(token), rules_version: GameProtocolEvent::RULES_VERSION)
                            .report(phase: "day", timer:, speaker_seat: 7, sent_at: "2026-12-02T18:20:31.250Z")
      end
    end
    let(:broadcasts) do
      [].tap do |messages|
        allow(described_class).to receive(:broadcast_to).and_wrap_original do |original, game, payload|
          messages << payload
          original.call(game, payload)
        end
        report.call
      end
    end

    before do
      freeze_time
      in_progress_game.update!(hide_roles: true)
      stub_connection(current_user: nil)
      subscribe(game_id: in_progress_game.id)
    end

    it "receives the phase, the timer, the speaker seat and the state's age" do
      expect { report.call }.to have_broadcasted_to(in_progress_game).from_channel(described_class)
        .with(scope: "host_state", phase: "day", timer:, speaker_seat: 7, age_ms: 0)
    end

    it "receives that message only, with no role, journal or writer" do
      expect(broadcasts).to eq([ { scope: "host_state", phase: "day", timer:, speaker_seat: 7, age_ms: 0 } ])
    end

    # At night the seat could be whom the host attends to while the don or the sheriff checks.
    context "when the state at night carries a seat" do
      let(:report) do
        lambda do
          GameHostStateService.new(in_progress_game, sender: GameWriter::Sender.api(token), rules_version: GameProtocolEvent::RULES_VERSION)
                              .report(phase: "night", timer: nil, speaker_seat: 7, sent_at: "2026-12-02T18:20:31.250Z")
        end
      end

      it "receives no seat" do
        expect(broadcasts).to eq([ { scope: "host_state", phase: "night", timer: nil, speaker_seat: nil, age_ms: 0 } ])
      end
    end
  end
end
