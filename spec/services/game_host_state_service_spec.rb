require "rails_helper"

# The API contract is covered in spec/requests/api/v1/game_host_states_spec.rb; this spec pins what a request cannot
# show: when the overlay hears of a state and that a game keeps one stored state.
RSpec.describe GameHostStateService do
  let_it_be(:token) { create(:api_token, user: create(:user, :judge)) }

  let(:game) { create(:game) }
  let(:service) { described_class.new(game, sender: GameWriter::Sender.api(token), rules_version: GameProtocolEvent::RULES_VERSION) }
  let(:viewers) { [] }
  let(:first) { { phase: "day", timer: nil, speaker_seat: 3, sent_at: "2026-12-02T18:20:00.000Z" } }

  before { allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| viewers << payload } }

  describe "#report" do
    context "when the surrounding transaction rolls back" do
      before do
        ActiveRecord::Base.transaction do
          service.report(first)
          raise ActiveRecord::Rollback
        end
      end

      it "tells the overlay nothing" do
        expect(viewers).to be_empty
      end
    end

    # A caller other than the API controller may pass any value; the model refuses it, nothing raises past Invalid.
    context "with a hash as sent_at" do
      it "raises Invalid on sent_at" do
        expect { service.report(first.merge(sent_at: { "a" => 1 })) }
          .to raise_error(described_class::Invalid) { |error| expect(error.errors).to eq(sent_at: [ :invalid ]) }
      end
    end

    context "without sent_at" do
      it "raises Invalid with sent_at blank" do
        expect { service.report(first.except(:sent_at)) }
          .to raise_error(described_class::Invalid) { |error| expect(error.errors).to eq(sent_at: [ :blank ]) }
      end
    end

    context "without sent_at after a stored state" do
      before { service.report(first) }

      it "raises Invalid with sent_at blank" do
        expect { service.report(first.except(:sent_at)) }
          .to raise_error(described_class::Invalid) { |error| expect(error.errors).to eq(sent_at: [ :blank ]) }
      end
    end

    context "with a newer state" do
      let!(:stored_id) { service.report(first).host_state.id }

      before { service.report(first.merge(phase: "night", sent_at: "2026-12-02T18:21:00.000Z")) }

      it "updates the one stored state in place" do
        expect(GameHostState.where(game:).pluck(:id, :phase)).to eq([ [ stored_id, "night" ] ])
      end
    end
  end
end
