require "rails_helper"

RSpec.describe GameWriterService do
  let_it_be(:user) { create(:user) }
  let_it_be(:token) { create(:api_token, user:) }
  let_it_be(:other_token) { create(:api_token, user:) }

  let(:game) { create(:game) }
  let(:sender) { GameWriter::Sender.api(token) }
  let(:service) { described_class.new(game, sender) }
  let(:now) { Time.zone.parse("2026-12-02 18:00:02") }
  let(:writer) { game.reload.game_writer }
  let(:holder) { writer.slice(:user_id, :api_token_id, :web_id, :claimed_at, :released_at).symbolize_keys }
  let(:sent) { [] }
  let(:targets) { [] }

  before do
    travel_to now
    allow(LiveProtocolChannel).to receive(:broadcast_to) do |target, payload|
      targets << target
      sent << payload
    end
  end

  shared_examples "a conflict" do |call|
    it "raises with the writer on record" do
      expect { instance_exec(&call) }.to raise_error(described_class::Conflict) { |error| expect(error.writer).to eq(writer) }
    end

    it "keeps the writer" do
      expect { capture { instance_exec(&call) } }.not_to(change { holder })
    end
  end

  def capture
    yield
  rescue described_class::Conflict
    nil
  end

  describe GameWriterService::Conflict do
    let(:record) { build(:game_writer) }

    it "says another writer leads, with the writer" do
      expect([ described_class.new(record).message, described_class.new(record).writer ]).to eq([ "Another writer leads this game", record ])
    end
  end

  describe "#claim_for_write!" do
    let(:claim) { -> { service.claim_for_write! } }

    context "when the game never had a writer" do
      before { service.claim_for_write! }

      it "claims it for the sender" do
        expect(holder).to eq(user_id: user.id, api_token_id: token.id, web_id: nil, claimed_at: now, released_at: nil)
      end

      it "tells the judges who leads" do
        expect(sent).to eq([ { scope: "writer", writer: GameWriterSerializer.new(writer).for_judges } ])
      end

      it "tells the judges of this game" do
        expect(targets).to eq([ game ])
      end
    end

    context "when the claim is rolled back by an outer transaction" do
      before do
        ActiveRecord::Base.transaction do
          service.claim_for_write!
          raise ActiveRecord::Rollback
        end
      end

      it "tells nobody" do
        expect(sent).to be_empty
      end
    end

    context "when the sender leads" do
      before { create(:game_writer, :api, game:, user:, api_token: token, claimed_at: 1.hour.ago) }

      it "keeps the claim as it was" do
        expect { service.claim_for_write! }.not_to(change { holder })
      end

      it "tells nobody" do
        service.claim_for_write!
        expect(sent).to be_empty
      end
    end

    context "when the sender led last and released" do
      let!(:record) { create(:game_writer, :api, :released, game:, user:, api_token: token, claimed_at: 1.hour.ago) }

      before { service.claim_for_write! }

      it "claims it again from now" do
        expect([ writer.claimed_at, writer.released_at ]).to eq([ now, nil ])
      end

      it "keeps the claim on its record" do
        expect(GameWriter.where(game:).pluck(:id)).to eq([ record.id ])
      end

      it "tells the judges" do
        expect(sent.map { |payload| payload[:scope] }).to eq([ "writer" ])
      end
    end

    context "when another writer leads" do
      before { create(:game_writer, :api, game:, user:, api_token: other_token) }

      it_behaves_like "a conflict", -> { service.claim_for_write! }
    end

    context "when another writer led last and released" do
      before { create(:game_writer, :released, game:, user:, web_id: "w1") }

      it_behaves_like "a conflict", -> { service.claim_for_write! }
    end
  end

  describe "#claim!" do
    context "when the game never had a writer" do
      let!(:result) { service.claim!(take_over: false) }

      it "claims it for the sender" do
        expect(holder).to eq(user_id: user.id, api_token_id: token.id, web_id: nil, claimed_at: now, released_at: nil)
      end

      it "returns the writer" do
        expect(result).to eq(writer)
      end

      it "tells the judges" do
        expect(sent.map { |payload| payload[:scope] }).to eq([ "writer" ])
      end
    end

    context "when the sender leads" do
      before { create(:game_writer, :api, game:, user:, api_token: token, claimed_at: 1.hour.ago) }

      it "keeps the claim as it was" do
        expect { service.claim!(take_over: false) }.not_to(change { holder })
      end

      it "keeps it with a take over too" do
        expect { service.claim!(take_over: true) }.not_to(change { holder })
      end

      it "tells nobody" do
        service.claim!(take_over: true)
        expect(sent).to be_empty
      end
    end

    context "when the sender released the game itself" do
      before do
        create(:game_writer, :api, :released, game:, user:, api_token: token, claimed_at: 1.hour.ago)
        service.claim!(take_over: false)
      end

      it "claims it again from now" do
        expect([ writer.claimed_at, writer.released_at ]).to eq([ now, nil ])
      end
    end

    context "when another writer released the game" do
      before do
        create(:game_writer, :released, game:, user:, web_id: "w1")
        service.claim!(take_over: false)
      end

      it "claims it for the sender" do
        expect(holder).to eq(user_id: user.id, api_token_id: token.id, web_id: nil, claimed_at: now, released_at: nil)
      end
    end

    context "when another writer claimed and released the game at a known time" do
      before { create(:game_writer, :released, game:, user:, web_id: "w1", claimed_at: Time.zone.parse("2026-12-02 17:00:00.1239")) }

      it "claims it for a sender that knows of that claim" do
        service.claim!(take_over: false, last_claimed_at: "2026-12-02T17:00:00.123Z")
        expect(holder).to include(api_token_id: token.id, released_at: nil)
      end

      it "claims it with a take over whatever the sender knows" do
        service.claim!(take_over: true, last_claimed_at: "2026-12-02T16:00:00.000Z")
        expect(holder).to include(api_token_id: token.id, released_at: nil)
      end

      it "claims it for a sender that names no claim" do
        service.claim!(take_over: false, last_claimed_at: "")
        expect(holder).to include(api_token_id: token.id, released_at: nil)
      end

      it_behaves_like "a conflict", -> { service.claim!(take_over: false, last_claimed_at: "2026-12-02T16:00:00.000Z") }
    end

    context "when another writer leads" do
      before { create(:game_writer, game:, user:, web_id: "w1") }

      it_behaves_like "a conflict", -> { service.claim!(take_over: false) }

      context "with a take over" do
        let!(:record) { GameWriter.find_by(game:) }

        before { service.claim!(take_over: true) }

        it "keeps the claim on its record" do
          expect(GameWriter.where(game:).pluck(:id)).to eq([ record.id ])
        end

        it "makes the sender the writer" do
          expect(holder).to eq(user_id: user.id, api_token_id: token.id, web_id: nil, claimed_at: now, released_at: nil)
        end

        it "tells the judges" do
          expect(sent).to eq([ { scope: "writer", writer: GameWriterSerializer.new(writer).for_judges } ])
        end
      end
    end

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      context "when the game is free" do
        it "refuses as finished" do
          expect { service.claim!(take_over: true) }.to raise_error(ProtocolJournalService::GameFinished)
        end

        it "claims nothing" do
          expect { service.claim!(take_over: true) }.to raise_error(ProtocolJournalService::GameFinished)
          expect(GameWriter.where(game:)).to be_empty
        end

        it "tells nobody" do
          expect { service.claim!(take_over: true) }.to raise_error(ProtocolJournalService::GameFinished)
          expect(sent).to be_empty
        end
      end

      context "when another writer leads" do
        before { create(:game_writer, game:, user:, web_id: "w1") }

        it "refuses as finished, not as a conflict" do
          expect { service.claim!(take_over: false) }.to raise_error(ProtocolJournalService::GameFinished)
        end
      end

      context "when the sender leads" do
        before { create(:game_writer, :api, game:, user:, api_token: token, claimed_at: 1.hour.ago) }

        it "returns the writer: nothing new" do
          expect(service.claim!(take_over: false)).to eq(writer)
        end
      end
    end

    context "when the game is locked by another request" do
      before { allow(game).to receive(:with_lock).and_call_original }

      it "claims under the game lock" do
        service.claim!(take_over: false)
        expect(game).to have_received(:with_lock)
      end
    end
  end

  describe "#release!" do
    context "when the sender leads" do
      before do
        create(:game_writer, :api, game:, user:, api_token: token, claimed_at: 1.hour.ago)
        service.release!
      end

      it "releases the claim and keeps it on record" do
        expect([ writer.api_token_id, writer.released_at ]).to eq([ token.id, now ])
      end

      it "tells the judges" do
        expect(sent).to eq([ { scope: "writer", writer: GameWriterSerializer.new(writer).for_judges } ])
      end
    end

    context "when the sender already released" do
      before { create(:game_writer, :api, :released, game:, user:, api_token: token, released_at: 1.hour.ago) }

      it "keeps the first release" do
        expect { service.release! }.not_to(change { holder })
      end

      it "tells nobody" do
        service.release!
        expect(sent).to be_empty
      end
    end

    context "when another writer leads" do
      before { create(:game_writer, game:, user:, web_id: "w1") }

      it "changes nothing" do
        expect { service.release! }.not_to(change { holder })
      end

      it "tells nobody" do
        service.release!
        expect(sent).to be_empty
      end
    end

    context "when the game never had a writer" do
      it "does nothing" do
        expect { service.release! }.not_to change(GameWriter, :count)
      end
    end

    context "when the game is locked by another request" do
      before { allow(game).to receive(:with_lock).and_call_original }

      it "releases under the game lock" do
        service.release!
        expect(game).to have_received(:with_lock)
      end
    end
  end
end
