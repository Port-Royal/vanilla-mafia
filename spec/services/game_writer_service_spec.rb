require "rails_helper"

RSpec.describe GameWriterService do
  let_it_be(:user) { create(:user) }
  let_it_be(:token) { create(:api_token, user:) }
  let_it_be(:other_token) { create(:api_token, user:, name: "Tablet") }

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

      it "does not call the block" do
        expect { |block| service.claim_for_write!(&block) }.not_to yield_control
      end
    end

    context "with a block" do
      it "calls it once when the writer changes" do
        expect { |block| service.claim_for_write!(&block) }.to yield_control.once
      end

      it "leaves the message to the caller" do
        service.claim_for_write! { nil }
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

  # The judges' pages take the last message for the writer, so none may name a writer who is not stored any more.
  describe "a change another request makes between the commit and the message" do
    let(:other_service) { described_class.new(Game.find(game.id), GameWriter::Sender.api(other_token)) }
    let(:stored_message) { { scope: "writer", writer: GameWriterSerializer.new(writer).for_judges } }
    let(:meanwhile) { -> { other_service.claim!(take_over: true) } }
    let(:before_message) { [ meanwhile ] }

    before do
      allow(ActiveRecord).to receive(:after_all_transactions_commit).and_wrap_original do |original, &message|
        original.call do
          change = before_message.shift
          change.call if change
          message.call
        end
      end
    end

    context "when another writer takes over the game just claimed" do
      it "names the stored writer in the last message" do
        service.claim!(take_over: false)
        expect([ sent.last, sent.last[:writer][:device] ]).to eq([ stored_message, other_token.name ])
      end
    end

    context "when another writer takes over the game a write just claimed" do
      it "names the stored writer in the last message" do
        game.with_lock { service.claim_for_write! }
        expect([ sent.last, sent.last[:writer][:device] ]).to eq([ stored_message, other_token.name ])
      end
    end

    context "when another writer claims the game just released" do
      before { create(:game_writer, :api, game:, user:, api_token: token, claimed_at: 1.hour.ago) }

      it "names the stored writer in the last message" do
        service.release!
        expect([ sent.last, sent.last[:writer][:device] ]).to eq([ stored_message, other_token.name ])
      end
    end

    context "when the writer's record is deleted" do
      let(:meanwhile) { -> { GameWriter.where(game:).delete_all } }

      it "says that nobody leads" do
        service.claim!(take_over: false)
        expect(sent).to eq([ { scope: "writer", writer: nil } ])
      end
    end
  end

  describe "the lock the message is sent under" do
    let(:seen) { [] }
    let!(:depth) { Game.connection.open_transactions }

    before { allow(LiveProtocolChannel).to receive(:broadcast_to) { seen << Game.connection.open_transactions } }

    it "is held for a claim and a release" do
      service.claim!(take_over: false)
      service.release!
      expect(seen).to eq([ depth + 1 ] * 2)
    end
  end
end
