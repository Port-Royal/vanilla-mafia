require "rails_helper"

RSpec.describe TableOverlayChannel do
  before { stub_connection(current_user: nil) }

  describe "#subscribed" do
    context "with a table number" do
      before { subscribe(table: 2) }

      it "streams the table anonymously" do
        expect([ subscription.confirmed?, subscription.streams ]).to eq([ true, [ "table_overlay:2" ] ])
      end
    end

    context "with a table number given as text" do
      before { subscribe(table: "3") }

      it "streams the table" do
        expect(subscription).to have_stream_from("table_overlay:3")
      end
    end

    context "with a table number of two digits" do
      before { subscribe(table: 12) }

      it "streams the table" do
        expect(subscription).to have_stream_from("table_overlay:12")
      end
    end

    {
      "zero" => 0,
      "a leading zero" => "01",
      "trailing text" => "2a",
      "text" => "abc",
      "no table" => nil
    }.each do |label, table|
      context "with #{label}" do
        before { subscribe(table:) }

        it "rejects without streaming" do
          expect([ subscription.rejected?, subscription.streams ]).to eq([ true, [] ])
        end
      end
    end
  end

  describe "#subscribed without parameters" do
    it "rejects" do
      subscribe
      expect(subscription).to be_rejected
    end
  end

  describe "#report_current" do
    before do
      subscribe(table: 6)
      current
      perform(:report_current)
    end

    context "with a current game at the table" do
      let(:current) { create(:game, table_number: 6, played_on: Date.current) }

      it "sends its id, marked as an answer" do
        expect(transmissions.last).to eq("game_id" => current.id, "answer" => true)
      end
    end

    context "with no game at the table" do
      let(:current) { nil }

      it "sends an empty table" do
        expect(transmissions.last).to eq("game_id" => nil, "answer" => true)
      end
    end
  end

  describe "#report_current for table 1 given as text" do
    let_it_be(:no_table) { create(:game, table_number: nil, played_on: Date.current) }

    before do
      subscribe(table: "1")
      perform(:report_current)
    end

    it "counts the game without a table number" do
      expect(transmissions.last).to eq("game_id" => no_table.id, "answer" => true)
    end
  end

  describe ".broadcast_current" do
    context "with a current game at the table" do
      let_it_be(:game) { create(:game, table_number: 4, played_on: Date.current) }

      it "announces its id" do
        expect { described_class.broadcast_current(4) }
          .to have_broadcasted_to("table_overlay:4").with(game_id: game.id)
      end
    end

    context "with no game at the table" do
      it "announces an empty table" do
        expect { described_class.broadcast_current(5) }
          .to have_broadcasted_to("table_overlay:5").with(game_id: nil)
      end
    end
  end
end
