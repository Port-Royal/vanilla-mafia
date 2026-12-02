require "rails_helper"

RSpec.describe GameHostState do
  let_it_be(:game) { create(:game) }
  let_it_be(:token) { create(:api_token) }
  let_it_be(:other_token) { create(:api_token) }

  let(:timer) { { "mode" => "speech", "remaining_ms" => 42_000, "total_ms" => 60_000, "running" => true } }
  let(:attributes) do
    { game:, api_token: token, phase: "day", timer:, speaker_seat: 7, sent_at: Time.utc(2026, 12, 2, 18, 20, 31.25r), received_at: Time.utc(2026, 12, 2, 18, 20, 31.41r) }
  end
  let(:state) { described_class.new(attributes) }

  describe "associations" do
    it { is_expected.to belong_to(:game) }
    it { is_expected.to belong_to(:api_token).optional }
  end

  describe "validations" do
    it "accepts the contract's example" do
      expect(state).to be_valid
    end

    it { is_expected.to validate_inclusion_of(:phase).in_array(%w[deal day night pause]) }
    it { is_expected.to validate_presence_of(:sent_at) }
    it { is_expected.to validate_presence_of(:received_at) }
    it { is_expected.to validate_numericality_of(:speaker_seat).only_integer.is_greater_than_or_equal_to(1).is_less_than_or_equal_to(10).allow_nil }

    # A datetime column passes values that are not text through its cast unchanged.
    %i[sent_at received_at].each do |field|
      {
        "a number" => 1_733_163_631_999,
        "true" => true,
        "a list" => [ 1 ]
      }.each do |description, value|
        context "with #{description} as #{field}" do
          let(:attributes) { super().merge(field => value) }

          it "is invalid on #{field}" do
            expect(state.tap(&:validate).errors.details[field]).to eq([ { error: :invalid } ])
          end
        end
      end
    end

    context "without a timer" do
      let(:timer) { nil }

      it "is valid" do
        expect(state).to be_valid
      end
    end

    {
      "a timer that is not an object" => "60",
      "a timer without running" => { "mode" => "speech", "remaining_ms" => 1, "total_ms" => 2 },
      "a timer with an unknown key" => { "mode" => "speech", "remaining_ms" => 1, "total_ms" => 2, "running" => true, "seat" => 7 },
      "a blank mode" => { "mode" => "", "remaining_ms" => 1, "total_ms" => 2, "running" => true },
      "a mode that is not text" => { "mode" => 3, "remaining_ms" => 1, "total_ms" => 2, "running" => true },
      "a mode longer than 32 characters" => { "mode" => "m" * 33, "remaining_ms" => 1, "total_ms" => 2, "running" => true },
      "a total of zero" => { "mode" => "speech", "remaining_ms" => 0, "total_ms" => 0, "running" => true },
      "a total that is not an integer" => { "mode" => "speech", "remaining_ms" => 1, "total_ms" => 2.5, "running" => true },
      "a total given as text" => { "mode" => "speech", "remaining_ms" => 1, "total_ms" => "2", "running" => true },
      "a remaining time below zero" => { "mode" => "speech", "remaining_ms" => -1, "total_ms" => 2, "running" => true },
      "a remaining time above the total" => { "mode" => "speech", "remaining_ms" => 3, "total_ms" => 2, "running" => true },
      "a remaining time that is not an integer" => { "mode" => "speech", "remaining_ms" => "1", "total_ms" => 2, "running" => true },
      "running given as text" => { "mode" => "speech", "remaining_ms" => 1, "total_ms" => 2, "running" => "true" }
    }.each do |description, value|
      context "with #{description}" do
        let(:timer) { value }

        it "is invalid on the timer" do
          expect(state.tap(&:validate).errors.details[:timer]).to eq([ { error: :invalid } ])
        end
      end
    end

    {
      "a mode of 32 characters" => { "mode" => "m" * 32, "remaining_ms" => 1, "total_ms" => 2, "running" => true },
      "a remaining time of zero" => { "mode" => "speech", "remaining_ms" => 0, "total_ms" => 1, "running" => false },
      "a remaining time equal to the total" => { "mode" => "speech", "remaining_ms" => 2, "total_ms" => 2, "running" => false },
      "a timer from request parameters" => ActiveSupport::HashWithIndifferentAccess.new("mode" => "speech", "remaining_ms" => 1, "total_ms" => 2, "running" => true)
    }.each do |description, value|
      context "with #{description}" do
        let(:timer) { value }

        it "is valid" do
          expect(state).to be_valid
        end
      end
    end
  end

  describe ".parse_time" do
    {
      "ISO-8601 text in UTC" => [ "2026-12-02T18:20:31.250Z", Time.utc(2026, 12, 2, 18, 20, 31.25r) ],
      "ISO-8601 text with an offset" => [ "2026-12-02T21:20:31+03:00", Time.utc(2026, 12, 2, 18, 20, 31) ],
      "a date without a time" => [ "2026-12-02", nil ],
      "a time without the T" => [ "2026-12-02 18:20", nil ],
      "words" => [ "yesterday", nil ],
      "empty text" => [ "", nil ],
      "a number" => [ 1_733_163_631_999, nil ],
      "a Time" => [ Time.utc(2026, 12, 2), nil ],
      "nil" => [ nil, nil ]
    }.each do |description, (value, time)|
      context "with #{description}" do
        it "is #{time.inspect}" do
          expect(described_class.parse_time(value)).to eq(time)
        end
      end
    end
  end

  describe "#sent_at_text=" do
    before { state.sent_at_text = text }

    context "with ISO-8601 text" do
      let(:text) { "2026-12-02T18:20:31.250Z" }

      it "sets sent_at and is valid" do
        expect([ state.sent_at, state.valid? ]).to eq([ Time.utc(2026, 12, 2, 18, 20, 31.25r), true ])
      end
    end

    {
      "text that is not ISO-8601" => "2026-12-02 18:20",
      "a number" => 1_733_163_631_999,
      "false" => false,
      "an object" => { "a" => 1 }
    }.each do |description, value|
      context "with #{description}" do
        let(:text) { value }

        it "clears sent_at and is invalid on it, not blank" do
          expect([ state.sent_at, state.tap(&:validate).errors.details[:sent_at] ]).to eq([ nil, [ { error: :invalid } ] ])
        end
      end
    end

    { "nil" => nil, "empty text" => "" }.each do |description, value|
      context "with #{description}" do
        let(:text) { value }

        it "is blank on sent_at" do
          expect(state.tap(&:validate).errors.details[:sent_at]).to eq([ { error: :blank } ])
        end
      end
    end

    context "with unreadable text and then a Time" do
      let(:text) { "yesterday" }

      before { state.sent_at = Time.utc(2026, 12, 2) }

      it "is valid" do
        expect(state).to be_valid
      end
    end
  end

  describe "#sent_by?" do
    context "when a token stored it" do
      it "is true for the same token" do
        expect(state.sent_by?(GameWriter::Sender.api(token))).to be(true)
      end

      it "is false for another token" do
        expect(state.sent_by?(GameWriter::Sender.api(other_token))).to be(false)
      end

      it "is false for a web page of the token's user" do
        expect(state.sent_by?(GameWriter::Sender.web(token.user, "w1"))).to be(false)
      end
    end

    context "when nothing is on record for a web page" do
      let(:attributes) { super().merge(api_token: nil) }

      it "is false for a web page" do
        expect(state.sent_by?(GameWriter::Sender.web(token.user, "w1"))).to be(false)
      end
    end
  end

  describe "#repeated_by?" do
    let(:sender) { GameWriter::Sender.api(token) }

    {
      "an older sent_at" => [ Time.utc(2026, 12, 2, 18, 20, 30), true ],
      "the same sent_at" => [ Time.utc(2026, 12, 2, 18, 20, 31.25r), true ],
      "a newer sent_at" => [ Time.utc(2026, 12, 2, 18, 20, 31.26r), false ],
      "no sent_at" => [ nil, false ]
    }.each do |description, (sent_at, repeated)|
      context "with #{description} from the same writer" do
        it "is #{repeated}" do
          expect(state.repeated_by?(sender, sent_at)).to be(repeated)
        end
      end
    end

    context "with an older sent_at from another writer" do
      it "is false" do
        expect(state.repeated_by?(GameWriter::Sender.api(other_token), Time.utc(2026, 12, 2, 18))).to be(false)
      end
    end
  end

  describe "#public_payload" do
    it "holds the phase, the timer and the speaker only" do
      expect(state.public_payload).to eq(phase: "day", timer:, speaker_seat: 7)
    end
  end

  describe "#as_api" do
    it "adds both times, in UTC with milliseconds as JSON" do
      expect(state.as_api.as_json).to eq("phase" => "day", "timer" => timer, "speaker_seat" => 7, "sent_at" => "2026-12-02T18:20:31.250Z", "received_at" => "2026-12-02T18:20:31.410Z")
    end
  end

  describe "#overlay_payload" do
    it "adds how long ago the server received it, in whole milliseconds" do
      expect(state.overlay_payload(Time.utc(2026, 12, 2, 18, 20, 33.9104r))).to eq(phase: "day", timer:, speaker_seat: 7, age_ms: 2500)
    end

    it "rounds a half millisecond up" do
      expect(state.overlay_payload(Time.utc(2026, 12, 2, 18, 20, 33.9106r))[:age_ms]).to eq(2501)
    end
  end

  describe "storage" do
    before { state.save! }

    it "keeps the timer as given" do
      expect(described_class.find(state.id).timer).to eq(timer)
    end

    it "keeps the speaker seat in the day" do
      expect(described_class.find(state.id).speaker_seat).to eq(7)
    end

    # The seat only means something in the day; at night it could point at whom the host attends to, so it never
    # reaches the public overlay.
    %w[deal night pause].each do |phase|
      context "with a speaker seat in the #{phase} phase" do
        let(:attributes) { super().merge(phase:) }

        it "drops the seat" do
          expect([ state.speaker_seat, described_class.find(state.id).speaker_seat ]).to eq([ nil, nil ])
        end
      end
    end
  end
end
