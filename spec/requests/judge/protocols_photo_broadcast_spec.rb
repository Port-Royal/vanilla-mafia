# frozen_string_literal: true

require "rails_helper"

# A seat's name goes out with its player's photo, whoever puts the player there.
RSpec.describe "Overlay broadcasts of a seat's player" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:player) { create(:player, name: "Алиса") }
  let_it_be(:photographed) { create(:player, :with_photo, name: "Борис") }

  let(:game) { create(:game) }
  let(:participation) { create(:game_participation, game:, player:, seat: 3) }
  let(:photo_path) { OverlayPlayer.photo_path(photographed) }
  let(:message) { ->(value, **photo) { { scope: "participation", seat: 3, field: "player_name", value:, **photo } } }
  let(:autosave_name) do
    ->(value) { patch autosave_judge_protocol_path(game), params: { scope: "participation", seat: 3, field: "player_name", value: }, as: :json }
  end
  let(:sent) { [] }

  before do
    sign_in admin
    participation
    allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| sent << payload }
  end

  context "when a judge seats a player with a photo" do
    before { autosave_name.call("Борис") }

    it "sends the name with the photo" do
      expect(sent).to eq([ message.call("Борис", photo: photo_path) ])
    end

    it "sends the photo the page is drawn with" do
      get overlay_game_path(game)

      expect(Nokogiri::HTML(response.body).at_css("#seat-3 .overlay-photo img")["src"]).to eq(photo_path)
    end
  end

  context "when a judge types a new player" do
    before { autosave_name.call("Новенький") }

    it "sends the name without a photo" do
      expect(sent).to eq([ message.call("Новенький") ])
    end
  end

  context "when a judge empties the seat" do
    before { autosave_name.call("") }

    it "sends an empty name" do
      expect(sent).to eq([ message.call("") ])
    end
  end

  context "when another judge empties the seat right after the save" do
    before do
      allow(AutosaveGameProtocolService).to receive(:call).and_wrap_original do |call, **options|
        call.call(**options).tap { game.game_participations.find_by(seat: 3).destroy! }
      end
      autosave_name.call("Борис")
    end

    it "sends the seat as it is stored" do
      expect(sent).to eq([ message.call("") ])
    end
  end

  context "when the admin gives the seat to a player with a photo" do
    before do
      patch "/avo/resources/game_participations/#{participation.id}", params: { game_participation: { player_id: photographed.id } }
    end

    it "sends the name with the photo" do
      expect(sent).to eq([ message.call("Борис", photo: photo_path) ])
    end
  end
end
