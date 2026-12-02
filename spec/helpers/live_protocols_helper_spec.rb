require "rails_helper"

RSpec.describe LiveProtocolsHelper do
  let_it_be(:anna) { create(:user, player: create(:player, name: "Анна")) }

  let(:game) { create(:game) }
  let(:note) { Nokogiri::HTML.fragment(helper.writer_note(game.reload)).at_css("span.writer-note") }

  describe "#writer_note" do
    context "when MafHost leads" do
      before { create(:game_writer, :api, game:, user: anna) }

      it "says MafHost leads, in a grey line under the name" do
        expect([ note.text, note["class"] ]).to eq([ I18n.t("game_protocols.index.led_by_mafhost"), "writer-note block text-xs text-ink-muted" ])
      end
    end

    context "when a browser leads" do
      before { create(:game_writer, game:, user: anna) }

      it "names the user" do
        expect(note.text).to eq(I18n.t("game_protocols.index.led_by", user: "Анна"))
      end
    end

    context "when the claim was released" do
      before { create(:game_writer, :released, game:, user: anna) }

      it "says nothing" do
        expect(helper.writer_note(game.reload)).to be_nil
      end
    end

    context "when nobody ever led" do
      it "says nothing" do
        expect(helper.writer_note(game)).to be_nil
      end
    end
  end
end
