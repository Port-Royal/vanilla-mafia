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

    # The writer signal goes out after the commit and before the overlay's message: what another request does in between
    # happens there.
    context "when something happens between the commit and the overlay's message" do
      let(:reports) { [] }
      let(:newer) { first.merge(phase: "night", sent_at: "2026-12-02T18:20:01.000Z") }

      before do
        freeze_time
        allow(LiveProtocolChannel).to receive(:broadcast_to) { meanwhile.call }
        reports << service.report(first)
      end

      context "when a newer state is stored and sent" do
        let(:meanwhile) do
          lambda do
            described_class.new(Game.find(game.id), sender: GameWriter::Sender.api(token), rules_version: GameProtocolEvent::RULES_VERSION).report(newer)
          end
        end

        it "does not send the older state after it" do
          expect(viewers.pluck(:phase)).to eq(%w[night night])
        end

        it "answers with the state this request stored" do
          expect(reports.map { |result| [ result.applied, result.host_state.phase ] }).to eq([ [ true, "day" ] ])
        end
      end

      context "when time passes" do
        let(:meanwhile) { -> { travel 2.seconds } }

        it "tells the overlay how old the state is" do
          expect(viewers).to eq([ { scope: "host_state", phase: "day", timer: nil, speaker_seat: 3, age_ms: 2000 } ])
        end
      end

      context "when the state is removed" do
        let(:meanwhile) { -> { GameHostState.where(game:).delete_all } }

        it "tells the overlay nothing" do
          expect(viewers).to be_empty
        end
      end
    end

    describe "the lock the overlay's message is sent under" do
      let(:depths) { [] }
      let!(:depth) { Game.connection.open_transactions }

      before do
        allow(GameProtocolChannel).to receive(:broadcast_to) { depths << Game.connection.open_transactions }
        service.report(first)
        allow(game).to receive(:with_stored_state)
      end

      it "is held for the message" do
        expect(depths).to eq([ depth + 1 ])
      end

      it "is not taken by a retry, which changes nothing" do
        service.report(first)

        expect(game).not_to have_received(:with_stored_state)
      end
    end
  end
end
