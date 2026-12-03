require "rails_helper"

RSpec.describe GameProtocolEvent do
  let_it_be(:game) { create(:game) }
  let_it_be(:role_don) { create(:role, code: "don") }
  # Outcomes write to seated players, so the seats they name are taken.
  let_it_be(:seated) { [ 1, 2, 5 ].map { |seat| create(:game_participation, game:, seat:, role_code: nil) } }

  let(:event) { build(:game_protocol_event, game:, **attrs) }
  let(:attrs) { {} }

  describe "associations" do
    it { is_expected.to belong_to(:game) }
  end

  describe "validations" do
    subject { create(:game_protocol_event, game:) }

    it { is_expected.to validate_presence_of(:client_id) }
    it { is_expected.to validate_presence_of(:action_id) }
    it { is_expected.to validate_length_of(:client_id).is_at_most(64) }
    it { is_expected.to validate_length_of(:action_id).is_at_most(64) }
    it { is_expected.to validate_uniqueness_of(:client_id).scoped_to(:game_id) }
    it { is_expected.to validate_uniqueness_of(:position).scoped_to(:game_id) }
    it { is_expected.to validate_inclusion_of(:kind).in_array(described_class::KINDS) }
    it { is_expected.to validate_inclusion_of(:phase).in_array(described_class::PHASES) }
    it { is_expected.to validate_numericality_of(:position).only_integer }
    it { is_expected.to validate_numericality_of(:day_number).only_integer.is_greater_than_or_equal_to(0) }
    it { is_expected.to validate_numericality_of(:actor_seat).only_integer.is_in(1..10).allow_nil }
  end

  it "knows every kind of the protocol" do
    expect(described_class::KINDS).to eq(%w[
      roles deal speaker suspect red team check_request claim shown_check nominate nomination_cancelled note vote
      round_closed round_cancelled vote_skipped leaving_closed shot miss_shot don_check sheriff_check night_closed best_move
      will foul tech sanction_cancelled player_left player_restored game_finished
    ])
  end

  it "knows every phase" do
    expect(described_class::PHASES).to eq(%w[deal day night])
  end

  # machine.js exports the same number and Vitest checks it against the same fixtures.
  describe "RULES_VERSION" do
    let(:fixtures) { Rails.root.glob("spec/fixtures/live_protocol/conformance/*.json") }

    it "has conformance fixtures to check against" do
      expect(fixtures).not_to be_empty
    end

    it "is the rules version of every conformance fixture" do
      expect(fixtures.map { |path| JSON.parse(path.read)["rules_version"] }.uniq).to eq([ described_class::RULES_VERSION ])
    end
  end

  describe "the field an error lands on" do
    before { event.valid? }

    {
      "target_seats outside the seats" => [ { target_seats: [ 11 ] }, [ :target_seats ] ],
      "metadata that is not a hash" => [ { metadata: "text" }, [ :metadata ] ],
      "roles without a roles hash" => [ { kind: "roles", metadata: { "roles" => "don" } }, [ :metadata ] ],
      "player_left with a bad reason" => [ { kind: "player_left", target_seats: [ 2 ], metadata: { "reason" => "bored" } }, [ :metadata ] ],
      "player_left naming nobody" => [ { kind: "player_left", metadata: { "reason" => "killed" } }, [ :target_seats ] ],
      "player_restored naming nobody" => [ { kind: "player_restored" }, [ :target_seats ] ],
      "game_finished with a bad result" => [ { kind: "game_finished", metadata: { "result" => "in_progress" } }, [ :metadata ] ]
    }.each do |name, (given, fields)|
      context "with #{name}" do
        let(:attrs) { given }

        it "names #{fields.join(', ')}" do
          expect(event.errors.attribute_names).to eq(fields)
        end
      end
    end
  end

  describe "target_seats" do
    [ [ [ 0 ], false ], [ [ 11 ], false ], [ [ "3" ], false ], [ [ 1, 10 ], true ], [ [], true ], [ "3", false ] ].each do |seats, valid|
      context "when #{seats.inspect}" do
        let(:attrs) { { target_seats: seats } }

        it "is #{valid ? 'valid' : 'invalid'}" do
          expect(event.valid?).to be(valid)
        end
      end
    end

    %w[player_left player_restored].each do |kind|
      context "when #{kind} names nobody" do
        let(:attrs) { { kind:, target_seats: [], metadata: { "reason" => "killed" } } }

        it "is invalid" do
          expect(event).not_to be_valid
        end
      end
    end
  end

  describe "metadata" do
    [ "text", [ 1 ], 5 ].each do |value|
      context "when it is #{value.inspect}" do
        let(:attrs) { { metadata: value } }

        it "is invalid" do
          expect(event).not_to be_valid
        end
      end
    end

    context "when an outcome kind has an array for metadata" do
      let(:attrs) { { kind: "roles", metadata: [ 1 ] } }

      it "is invalid without raising" do
        expect(event).not_to be_valid
      end
    end

    context "when it is a hash" do
      let(:attrs) { { metadata: { "any" => "thing" } } }

      it "is valid" do
        expect(event).to be_valid
      end
    end

    { "killed" => true, "voted" => true, "removed" => true, "bored" => false, nil => false }.each do |reason, valid|
      context "when player_left has reason #{reason.inspect}" do
        let(:attrs) { { kind: "player_left", target_seats: [ 2 ], metadata: { "reason" => reason } } }

        it "is #{valid ? 'valid' : 'invalid'}" do
          expect(event.valid?).to be(valid)
        end
      end
    end

    { "peace_victory" => true, "mafia_victory" => true, "draw" => true, "in_progress" => false, nil => false }.each do |result, valid|
      context "when game_finished has result #{result.inspect}" do
        let(:attrs) { { kind: "game_finished", metadata: { "result" => result } } }

        it "is #{valid ? 'valid' : 'invalid'}" do
          expect(event.valid?).to be(valid)
        end
      end
    end

    {
      [ "don_check", [ 2 ], "sheriff" ] => true,
      [ "don_check", [ 2 ], "not_sheriff" ] => true,
      [ "don_check", [ 2 ], "red" ] => false,
      [ "don_check", [ 2 ], nil ] => false,
      [ "don_check", [], nil ] => true,
      [ "don_check", [], "sheriff" ] => false,
      [ "sheriff_check", [ 2 ], "red" ] => true,
      [ "sheriff_check", [ 2 ], "black" ] => true,
      [ "sheriff_check", [ 2 ], "sheriff" ] => false,
      [ "sheriff_check", [], nil ] => true
    }.each do |(kind, targets, result), valid|
      context "when #{kind} on #{targets.inspect} gives #{result.inspect}" do
        let(:attrs) { { kind:, phase: "night", target_seats: targets, metadata: { "result" => result } } }

        it "is #{valid ? 'valid' : 'invalid'}" do
          expect(event.valid?).to be(valid)
        end
      end
    end

    {
      [ "foul", [ 3 ], {} ] => true,
      [ "foul", [], {} ] => false,
      [ "tech", [ 3, 4 ], {} ] => false,
      [ "sanction_cancelled", [ 3 ], { "sanction" => "foul" } ] => true,
      [ "sanction_cancelled", [ 3 ], { "sanction" => "tech" } ] => true,
      [ "sanction_cancelled", [ 3 ], { "sanction" => "bogus" } ] => false,
      [ "sanction_cancelled", [ 3 ], {} ] => false,
      [ "sanction_cancelled", [], { "sanction" => "foul" } ] => false
    }.each do |(kind, targets, metadata), valid|
      context "when #{kind} names #{targets.inspect} with #{metadata.inspect}" do
        let(:attrs) { { kind:, target_seats: targets, metadata: } }

        it "is #{valid ? 'valid' : 'invalid'}" do
          expect(event.valid?).to be(valid)
        end
      end
    end

    describe "of a claim" do
      let(:attrs) { { kind: "claim", actor_seat: 9, metadata: { "role" => "sheriff", "speech_seat" => 6 }.merge(changed) } }
      let(:changed) { {} }

      it "is valid with an actor, a role and the speech" do
        expect(event).to be_valid
      end

      context "with the don claimed" do
        let(:changed) { { "role" => "don" } }

        it "is valid" do
          expect(event).to be_valid
        end
      end

      {
        "a role nobody can claim" => { "role" => "mafia" },
        "no role" => { "role" => nil },
        "no speech" => { "speech_seat" => nil },
        "a speech outside the seats" => { "speech_seat" => 11 },
        "a speech given as text" => { "speech_seat" => "6" },
        "a speech between the seats" => { "speech_seat" => 6.5 }
      }.each do |name, given|
        context "with #{name}" do
          let(:changed) { given }

          it "finds the metadata invalid" do
            event.valid?

            expect(event.errors.details).to eq(metadata: [ { error: :invalid } ])
          end
        end
      end

      context "with a seat it names" do
        let(:attrs) { { kind: "claim", actor_seat: 9, target_seats: [ 5 ], metadata: { "role" => "sheriff", "speech_seat" => 6 } } }

        it "finds the target seats invalid" do
          event.valid?

          expect(event.errors.details).to eq(target_seats: [ { error: :invalid } ])
        end
      end

      context "with no actor" do
        let(:attrs) { { kind: "claim", metadata: { "role" => "sheriff", "speech_seat" => 6 } } }

        it "finds the actor blank" do
          event.valid?

          expect(event.errors.details).to eq(actor_seat: [ { error: :blank } ])
        end
      end
    end

    describe "of a shown check" do
      let(:attrs) { { kind: "shown_check", actor_seat: 9, target_seats: targets, metadata: { "result" => result, "speech_seat" => 6 } } }
      let(:targets) { [ 5 ] }
      let(:result) { "red" }

      %w[red black sheriff not_sheriff].each do |shown|
        context "when it shows #{shown}" do
          let(:result) { shown }

          it "is valid" do
            expect(event).to be_valid
          end
        end
      end

      [ nil, "peace" ].each do |shown|
        context "when it shows #{shown.inspect}" do
          let(:result) { shown }

          it "finds the metadata invalid" do
            event.valid?

            expect(event.errors.details).to eq(metadata: [ { error: :invalid } ])
          end
        end
      end

      [ [], [ 5, 3 ], [ 9 ] ].each do |seats|
        context "when it names #{seats.inspect}" do
          let(:targets) { seats }

          it "finds the target seats invalid" do
            event.valid?

            expect(event.errors.details).to eq(target_seats: [ { error: :invalid } ])
          end
        end
      end

      context "with no speech" do
        let(:attrs) { { kind: "shown_check", actor_seat: 9, target_seats: [ 5 ], metadata: { "result" => "red" } } }

        it "names the metadata" do
          event.valid?

          expect(event.errors.attribute_names).to eq([ :metadata ])
        end
      end

      context "with no actor" do
        let(:attrs) { { kind: "shown_check", target_seats: [ 5 ], metadata: { "result" => "red", "speech_seat" => 6 } } }

        it "names the actor" do
          event.valid?

          expect(event.errors.attribute_names).to eq([ :actor_seat ])
        end
      end
    end

    describe "of a will" do
      let(:parts) { { "sheriff" => nil, "wheel" => nil, "red" => [], "black" => [] } }

      {
        "an old will with only text" => [ "план", {} ],
        "a will with text and no seat named" => [ "план", { "sheriff" => nil, "wheel" => nil, "red" => [], "black" => [] } ],
        "a will naming every part" => [ nil, { "sheriff" => 9, "wheel" => 8, "red" => [ 2, 3 ], "black" => [ 4 ] } ],
        "a will naming only the sheriff" => [ nil, { "sheriff" => 9 } ],
        "a will naming only the wheel" => [ nil, { "wheel" => 8 } ],
        "a will naming only red seats" => [ nil, { "red" => [ 2 ] } ],
        "a will naming only black seats" => [ nil, { "black" => [ 10 ] } ]
      }.each do |name, (text, metadata)|
        context "with #{name}" do
          let(:attrs) { { kind: "will", actor_seat: 5, text:, metadata: } }

          it "is valid" do
            expect(event).to be_valid
          end
        end
      end

      {
        "the leaving player as the sheriff" => { "sheriff" => 5 },
        "the leaving player as the wheel" => { "wheel" => 5 },
        "the leaving player among the red" => { "red" => [ 2, 5 ] },
        "the leaving player among the black" => { "black" => [ 5 ] },
        "no seat as the sheriff" => { "sheriff" => 11 },
        "no seat as the wheel" => { "wheel" => 0 },
        "no seat among the red" => { "red" => [ 11 ] },
        "a text seat among the black" => { "black" => [ "3" ] },
        "a fractional seat among the red" => { "red" => [ 2.5 ] },
        "a seat both red and black" => { "red" => [ 2, 3 ], "black" => [ 3 ] },
        "a list as the sheriff" => { "sheriff" => [ 2, 3 ] },
        "a list as the wheel" => { "wheel" => [ 2 ] },
        "a seat for the red list" => { "red" => 2 },
        "a seat for the black list" => { "black" => 2 }
      }.each do |name, named|
        context "with #{name}" do
          let(:attrs) { { kind: "will", actor_seat: 5, metadata: parts.merge(named) } }

          it "calls the metadata invalid" do
            event.valid?

            expect(event.errors.details).to eq(metadata: [ { error: :invalid } ])
          end
        end
      end

      [ nil, " " ].each do |text|
        context "with no seat named and text #{text.inspect}" do
          let(:attrs) { { kind: "will", actor_seat: 5, text:, metadata: parts } }

          it "calls the text blank" do
            event.valid?

            expect(event.errors.details).to eq(text: [ { error: :blank } ])
          end
        end
      end

      context "with an old will with no text" do
        let(:attrs) { { kind: "will", actor_seat: 5, metadata: {} } }

        it "is invalid" do
          expect(event).not_to be_valid
        end
      end

      context "with no leaving player" do
        let(:attrs) { { kind: "will", text: "план", metadata: parts.merge("sheriff" => 9) } }

        it "calls the leaving player blank" do
          event.valid?

          expect(event.errors.details).to eq(actor_seat: [ { error: :blank } ])
        end
      end

      context "with no leaving player and nothing else either" do
        let(:attrs) { { kind: "will", metadata: parts } }

        it "names only the leaving player" do
          event.valid?

          expect(event.errors.details).to eq(actor_seat: [ { error: :blank } ])
        end
      end
    end

    context "when a check has no result key" do
      let(:attrs) { { kind: "sheriff_check", phase: "night", target_seats: [ 2 ], metadata: {} } }

      it "names the metadata" do
        event.valid?

        expect(event.errors.attribute_names).to eq([ :metadata ])
      end
    end

    context "when roles carries no roles hash" do
      let(:attrs) { { kind: "roles", metadata: { "roles" => "don" } } }

      it "is invalid" do
        expect(event).not_to be_valid
      end
    end

    context "when roles carries a roles hash" do
      let(:attrs) { { kind: "roles", metadata: { "roles" => { "1" => "don" } } } }

      it "is valid" do
        expect(event).to be_valid
      end
    end
  end

  context "with a best move without an actor in a game where every player is seated" do
    let(:attrs) { { kind: "best_move", target_seats: [ 1, 2, 5 ] } }

    it "calls only the actor blank" do
      event.valid?

      expect(event.errors.details).to eq(actor_seat: [ { error: :blank } ])
    end
  end

  # An outcome writes to the player on a seat, so a seat it names must be taken in this game.
  describe "the seats an outcome writes to" do
    let_it_be(:unseated) { create(:game_participation, game:, seat: nil, role_code: nil) }
    let_it_be(:other_game_seat) { create(:game_participation, seat: 7, role_code: nil) }

    before { event.valid? }

    {
      "roles for taken seats" => { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don", "2" => nil } } },
      "player_left of a taken seat" => { kind: "player_left", target_seats: [ 2 ], metadata: { "reason" => "killed" } },
      "player_restored of a taken seat" => { kind: "player_restored", target_seats: [ 1, 5 ] },
      "best_move by a taken seat" => { kind: "best_move", actor_seat: 5, target_seats: [ 1, 2, 7 ] },
      "best_move declined by a taken seat" => { kind: "best_move", actor_seat: 5, target_seats: [] },
      "roles giving two seats the same role" => { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don", "2" => "don" } } },
      "roles with the previous roles of taken seats" => { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don" }, "previous_roles" => { "1" => nil, "2" => "don" } } },
      "player_left naming a taken seat twice" => { kind: "player_left", target_seats: [ 2, 2 ], metadata: { "reason" => "killed" } }
    }.each do |name, given|
      context "with #{name}" do
        let(:attrs) { given }

        it "is valid" do
          expect(event.errors.details).to eq({})
        end
      end
    end

    {
      "roles for an empty seat" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don", "7" => nil } } }, { metadata: [ { error: :not_seated } ] } ],
      "roles for a seat that is no number" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "x" => nil } } }, { metadata: [ { error: :not_seated } ] } ],
      "roles with an unknown role" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "nobody" } } }, { metadata: [ { error: :invalid } ] } ],
      "roles with a role that is no text" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => [ "don" ] } } }, { metadata: [ { error: :invalid } ] } ],
      "previous roles that are text" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don" }, "previous_roles" => "x" } }, { metadata: [ { error: :invalid } ] } ],
      "previous roles that are a number" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don" }, "previous_roles" => 42 } }, { metadata: [ { error: :invalid } ] } ],
      "previous roles that are true" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don" }, "previous_roles" => true } }, { metadata: [ { error: :invalid } ] } ],
      "previous roles for an empty seat" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don" }, "previous_roles" => { "7" => nil } } }, { metadata: [ { error: :not_seated } ] } ],
      "previous roles with an unknown role" => [ { kind: "roles", phase: "deal", metadata: { "roles" => { "1" => "don" }, "previous_roles" => { "1" => "nobody" } } }, { metadata: [ { error: :invalid } ] } ],
      "player_left of an empty seat" => [ { kind: "player_left", target_seats: [ 2, 7 ], metadata: { "reason" => "voted" } }, { target_seats: [ { error: :not_seated } ] } ],
      "player_left with seats as text" => [ { kind: "player_left", target_seats: "2", metadata: { "reason" => "voted" } }, { target_seats: [ { error: :invalid } ] } ],
      "player_restored of an empty seat" => [ { kind: "player_restored", target_seats: [ 7 ] }, { target_seats: [ { error: :not_seated } ] } ],
      "best_move with no actor" => [ { kind: "best_move", target_seats: [ 1, 2, 5 ] }, { actor_seat: [ { error: :blank } ] } ],
      "best_move by an empty seat" => [ { kind: "best_move", actor_seat: 7, target_seats: [ 1, 2, 5 ] }, { actor_seat: [ { error: :not_seated } ] } ]
    }.each do |name, (given, details)|
      context "with #{name}" do
        let(:attrs) { given }

        it "names the field and the reason" do
          expect(event.errors.details).to eq(details)
        end
      end
    end

    context "with an unknown role for an empty seat" do
      let(:attrs) { { kind: "roles", phase: "deal", metadata: { "roles" => { "7" => "nobody" } } } }

      it "names both reasons" do
        expect(event.errors.details).to eq(metadata: [ { error: :invalid }, { error: :not_seated } ])
      end
    end

    context "with the not_seated message" do
      let(:attrs) { { kind: "player_restored", target_seats: [ 7 ] } }

      it "is translated" do
        expect(event.errors.full_messages).to eq([ "#{GameProtocolEvent.human_attribute_name(:target_seats)} #{I18n.t('activerecord.errors.models.game_protocol_event.not_seated')}" ])
      end
    end
  end

  describe ".removable_group?" do
    let!(:first) { create(:game_protocol_event, game:, position: 1, action_id: "a", kind:, day_number: 2, actor_seat: 5, text: "текст", **move) }
    let(:move) { {} }
    let!(:last) { create(:game_protocol_event, game:, position: 2, action_id: "b", kind: "speaker", day_number: 2) }
    let(:kind) { "foul" }

    it "allows the last action of any kind" do
      expect(described_class.removable_group?([ last ])).to be(true)
    end

    it "allows a group that reaches the last position" do
      expect(described_class.removable_group?([ first, last ])).to be(true)
    end

    it "refuses a middle action of another kind" do
      expect(described_class.removable_group?([ first ])).to be(false)
    end

    %w[suspect red team check_request note will best_move].each do |deletable|
      context "when a middle action is #{deletable}" do
        let(:kind) { deletable }

        it "allows it" do
          expect(described_class.removable_group?([ first ])).to be(true)
        end
      end
    end

    {
      "claim" => { actor_seat: 9, metadata: { "role" => "sheriff", "speech_seat" => 6 } },
      "shown_check" => { actor_seat: 9, target_seats: [ 5 ], metadata: { "result" => "red", "speech_seat" => 6 } }
    }.each do |deletable, given|
      context "when a middle action is #{deletable}" do
        let(:kind) { deletable }
        let(:move) { given }

        it "allows it" do
          expect(described_class.removable_group?([ first ])).to be(true)
        end
      end
    end

    context "when a middle action is a nomination" do
      let(:kind) { "nominate" }

      it "allows it while the day has no votes" do
        expect(described_class.removable_group?([ first ])).to be(true)
      end

      context "with a vote that day" do
        before { create(:game_protocol_event, game:, position: 3, kind: "vote", day_number: 2) }

        it "refuses it" do
          expect(described_class.removable_group?([ first ])).to be(false)
        end
      end

      context "with a vote on another day" do
        before { create(:game_protocol_event, game:, position: 3, kind: "vote", day_number: 1) }

        it "allows it" do
          expect(described_class.removable_group?([ first ])).to be(true)
        end
      end

      context "with a vote that day in another game" do
        before { create(:game_protocol_event, position: 3, kind: "vote", day_number: 2) }

        it "allows it" do
          expect(described_class.removable_group?([ first ])).to be(true)
        end
      end
    end

    context "when a middle action is a shown check of several seats" do
      let(:kind) { "shown_check" }
      let(:move) { { actor_seat: 9, target_seats: [ 5 ], metadata: { "result" => "red", "speech_seat" => 6 } } }
      let(:second) do
        create(:game_protocol_event, game:, position: 3, action_id: "a", kind: "shown_check", day_number: 2, actor_seat: 9,
                                     target_seats: [ 3 ], metadata: { "result" => "black", "speech_seat" => 6 })
      end

      before { create(:game_protocol_event, game:, position: 4, kind: "speaker") }

      it "allows the whole group" do
        expect(described_class.removable_group?([ first, second ])).to be(true)
      end
    end

    context "when only part of a middle group may be deleted" do
      let(:kind) { "note" }
      let(:other) { create(:game_protocol_event, game:, position: 3, action_id: "c", kind: "foul") }

      before { create(:game_protocol_event, game:, position: 4, kind: "speaker") }

      it "refuses the group" do
        expect(described_class.removable_group?([ first, other ])).to be(false)
      end
    end
  end

  describe "game association" do
    let!(:saved) { create(:game_protocol_event) }

    it "is destroyed with the game" do
      expect { saved.game.destroy! }.to change(described_class, :count).by(-1)
    end
  end
end
