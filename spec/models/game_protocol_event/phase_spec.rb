require "rails_helper"

RSpec.describe GameProtocolEvent::Phase do
  let(:event) do
    lambda do |kind, phase: "day", actor: nil, targets: [], metadata: {}|
      GameProtocolEvent.new(kind:, phase:, day_number: 0, actor_seat: actor, target_seats: targets, metadata:)
    end
  end
  let(:roles) { { "1" => "don", "2" => "sheriff", "3" => "mafia", "4" => "mafia" }.merge((5..10).to_h { |seat| [ seat.to_s, "peace" ] }) }
  let(:dealt) { [ event.call("deal", phase: "deal"), event.call("roles", phase: "deal", metadata: { "roles" => roles }) ] }
  let(:to_vote) { event.call("speaker") }
  let(:left) { ->(seat, reason, phase: "day") { event.call("player_left", phase:, targets: [ seat ], metadata: { "reason" => reason }) } }
  let(:round_closed) { ->(outcome, leaders = []) { event.call("round_closed", targets: leaders, metadata: { "outcome" => outcome, "leaders" => leaders }) } }
  let(:night_closed) { event.call("night_closed", phase: "night") }
  let(:leaving_closed) { event.call("leaving_closed") }
  let(:phase) { described_class.call(events) }

  context "with no events" do
    let(:events) { [] }

    it "is the start of the game" do
      expect(phase).to eq("start")
    end
  end

  context "with the deal recorded" do
    let(:events) { dealt.first(1) }

    it "is the deal" do
      expect(phase).to eq("deal")
    end
  end

  context "with the roles recorded" do
    let(:events) { dealt.last(1) }

    it "is the deal" do
      expect(phase).to eq("deal")
    end
  end

  context "with the deal and the roles recorded" do
    let(:events) { dealt }

    it "is the day" do
      expect(phase).to eq("day")
    end
  end

  context "with a speaker" do
    let(:events) { dealt + [ event.call("speaker", actor: 1) ] }

    it "is the day" do
      expect(phase).to eq("day")
    end
  end

  context "with the speeches over" do
    let(:events) { dealt + [ to_vote ] }

    it "is the voting" do
      expect(phase).to eq("voting")
    end
  end

  context "with a foul during the vote" do
    let(:events) { dealt + [ to_vote, event.call("foul", targets: [ 3 ]) ] }

    it "is still the voting" do
      expect(phase).to eq("voting")
    end
  end

  context "with a repeated vote" do
    let(:events) { dealt + [ to_vote, round_closed.call("repeat", [ 5, 6 ]) ] }

    it "is still the voting" do
      expect(phase).to eq("voting")
    end
  end

  context "with nobody voted out" do
    let(:events) { dealt + [ to_vote, round_closed.call("none") ] }

    it "is the night" do
      expect(phase).to eq("night")
    end
  end

  %w[vote_skipped round_cancelled].each do |kind|
    context "with #{kind}" do
      let(:events) { dealt + [ to_vote, event.call(kind) ] }

      it "is the night" do
        expect(phase).to eq("night")
      end
    end
  end

  context "with a player voted out" do
    let(:events) { dealt + [ to_vote, round_closed.call("leave", [ 5 ]), left.call(5, "voted") ] }

    it "is the day of the leaving speech" do
      expect(phase).to eq("day")
    end
  end

  context "with the vote just closed on a leaving player" do
    let(:events) { dealt + [ to_vote, round_closed.call("leave", [ 5 ]) ] }

    it "is the day of the leaving speech" do
      expect(phase).to eq("day")
    end
  end

  context "with voted out leaders who already left" do
    let(:events) { dealt + [ to_vote, left.call(5, "removed"), round_closed.call("leave", [ 5 ]) ] }

    it "is the night" do
      expect(phase).to eq("night")
    end
  end

  context "with the leaving speech closed" do
    let(:events) { dealt + [ to_vote, round_closed.call("leave", [ 5 ]), left.call(5, "voted"), leaving_closed ] }

    it "is the night" do
      expect(phase).to eq("night")
    end
  end

  context "with one of two leaving speeches closed" do
    let(:events) { dealt + [ to_vote, round_closed.call("leave", [ 5, 6 ]), left.call(5, "voted"), left.call(6, "voted"), leaving_closed ] }

    it "is still the day" do
      expect(phase).to eq("day")
    end
  end

  context "with both leaving speeches closed" do
    let(:events) { dealt + [ to_vote, round_closed.call("leave", [ 5, 6 ]), left.call(5, "voted"), left.call(6, "voted"), leaving_closed, leaving_closed ] }

    it "is the night" do
      expect(phase).to eq("night")
    end
  end

  context "with the game decided by the vote" do
    let(:events) do
      dealt + [ left.call(5, "removed"), left.call(6, "removed"), left.call(7, "removed"), to_vote,
                round_closed.call("leave", [ 8 ]), left.call(8, "voted"), leaving_closed ]
    end

    it "stays on the leaving speech until the game is finished" do
      expect(phase).to eq("day")
    end
  end

  context "with every black gone" do
    let(:events) do
      dealt + [ left.call(1, "removed"), left.call(3, "removed"), to_vote, round_closed.call("leave", [ 4 ]), left.call(4, "voted"), leaving_closed ]
    end

    it "stays on the leaving speech until the game is finished" do
      expect(phase).to eq("day")
    end
  end

  context "with more blacks than reds after the vote" do
    let(:events) do
      dealt + [ left.call(5, "removed"), left.call(6, "removed"), left.call(7, "removed"), left.call(8, "removed"), to_vote,
                round_closed.call("leave", [ 9 ]), left.call(9, "voted"), leaving_closed ]
    end

    it "stays on the leaving speech until the game is finished" do
      expect(phase).to eq("day")
    end
  end

  context "with the roles recorded ahead of the deal" do
    let(:events) { dealt.reverse + [ to_vote, round_closed.call("leave", [ 5 ]), left.call(5, "voted"), leaving_closed ] }

    it "keeps the roles through the deal" do
      expect(phase).to eq("night")
    end
  end

  context "with no roles dealt" do
    let(:events) { [ to_vote, round_closed.call("leave", [ 5 ]), left.call(5, "voted"), leaving_closed ] }

    it "takes the game as decided, like machine.js" do
      expect(phase).to eq("day")
    end
  end

  context "with a decided game taken back by a restored player" do
    let(:events) do
      dealt + [ left.call(5, "removed"), left.call(6, "removed"), left.call(7, "removed"), event.call("player_restored", targets: [ 7 ]),
                to_vote, round_closed.call("leave", [ 8 ]), left.call(8, "voted"), leaving_closed ]
    end

    it "is the night" do
      expect(phase).to eq("night")
    end
  end

  context "with a night event" do
    let(:events) { dealt + [ to_vote, event.call("vote_skipped"), event.call("miss_shot", phase: "night", actor: 1) ] }

    it "is the night" do
      expect(phase).to eq("night")
    end
  end

  context "with a quiet night closed" do
    let(:events) { dealt + [ to_vote, event.call("vote_skipped"), night_closed ] }

    it "is the day" do
      expect(phase).to eq("day")
    end
  end

  context "with the leaving speech of the night's kill closed" do
    let(:events) { dealt + [ to_vote, event.call("vote_skipped"), left.call(7, "killed", phase: "night"), night_closed, leaving_closed ] }

    it "is the day of the speeches" do
      expect(phase).to eq("day")
    end
  end

  context "with the next night's quiet vote after a kill" do
    let(:events) do
      dealt + [ to_vote, event.call("vote_skipped"), left.call(7, "killed", phase: "night"), night_closed, leaving_closed,
                to_vote, event.call("vote_skipped"), night_closed, to_vote, round_closed.call("leave", [ 5 ]), left.call(5, "voted"), leaving_closed ]
    end

    it "forgets the old kill" do
      expect(phase).to eq("night")
    end
  end

  context "with the game finished" do
    let(:events) { dealt + [ to_vote, event.call("game_finished", metadata: { "result" => "draw" }) ] }

    it "is finished" do
      expect(phase).to eq("finished")
    end
  end

  describe "::ALL" do
    it "lists the phases in the order of a game" do
      expect(described_class::ALL).to eq(%w[start deal day voting night finished])
    end
  end

  # Holds the replay to the stage of machine.js on every journal the conformance fixtures record.
  describe "on the conformance fixtures" do
    stage_phases = { "deal" => "deal", "roles" => "deal", "speech" => "day", "best_move" => "day", "leaving" => "day",
                     "vote" => "voting", "finished" => "finished" }

    # Before the first event the machine waits for the deal; the overlay calls that the start.
    expected_phase = lambda do |stage, events|
      if events.empty? then "start"
      elsif stage.start_with?("night") then "night"
      else stage_phases.fetch(stage)
      end
    end

    # The stage the machine reports after each step, with the journal as it stands then.
    stages_and_journals = lambda do |fixture|
      groups = []
      checks = fixture["steps"].filter_map do |step|
        if step["undo"]
          groups.pop unless step["error"]
        elsif step["events"].present?
          groups << step["events"].map { |attrs| GameProtocolEvent.new(attrs) }
        end
        [ step.dig("state", "stage"), groups.flatten ] if step.dig("state", "stage")
      end
      checks << [ fixture["state"]["stage"], groups.flatten ]
    end

    Rails.root.glob("spec/fixtures/live_protocol/conformance/*.json").each do |path|
      context "with #{path.basename}" do
        let(:checks) do
          stages_and_journals.call(JSON.parse(path.read)).map { |stage, events| [ stage, events, expected_phase.call(stage, events) ] }
        end

        it "follows the stage of the machine" do
          checks.each do |stage, events, expected|
            expect(described_class.call(events)).to eq(expected), "#{path.basename}: stage #{stage}"
          end
        end
      end
    end
  end
end
