# frozen_string_literal: true

require "rails_helper"

# A player or a competition is renamed, and a player's photo changed, away from any game. The overlays of the games in
# progress hear of it wherever it is done.
RSpec.describe "Overlay broadcasts of renames and new photos" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:competition) { create(:competition, name: "Осень") }

  let(:player) { create(:player, name: "Алиса") }
  let(:game) { create(:game, competition:, hide_roles: true) }
  let(:finished_game) { create(:game, competition:, result: "draw") }
  let(:photo) { fixture_file_upload("selfie.jpg", "image/jpeg") }
  let(:photo_path) { OverlayPlayer.photo_path(Player.find(player.id)) }
  let(:player_path_in_admin) { "/avo/resources/players/#{player.slug}" }
  let(:seat_message) { ->(target, seat, value, **photo) { [ target, { scope: "participation", seat:, field: "player_name", value:, **photo } ] } }
  let(:sent) { [] }

  before do
    sign_in admin
    create(:game_participation, game:, player:, seat: 3, role_code: create(:role, code: "don").code)
    create(:game_participation, game: finished_game, player:, seat: 4)
    allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] }
  end

  context "when the admin renames a player" do
    before { patch player_path_in_admin, params: { player: { name: "Алиса Новая" } } }

    it "sends the name to the game in progress, and no role" do
      expect(sent).to eq([ seat_message.call(game, 3, "Алиса Новая") ])
    end
  end

  context "when the player plays several games in progress" do
    let(:other_game) { create(:game, competition:) }

    before do
      create(:game_participation, game: other_game, player:, seat: 7)
      patch player_path_in_admin, params: { player: { name: "Алиса Новая" } }
    end

    it "sends the name to each" do
      expect(sent).to contain_exactly(seat_message.call(game, 3, "Алиса Новая"), seat_message.call(other_game, 7, "Алиса Новая"))
    end
  end

  context "when the player has no seat in the game" do
    before do
      game.game_participations.update_all(seat: nil)
      patch player_path_in_admin, params: { player: { name: "Алиса Новая" } }
    end

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the admin's edit of a player is refused" do
    before { patch player_path_in_admin, params: { player: { name: "" } } }

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the admin uploads a photo" do
    let(:stored) { [] }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to) do |target, payload|
        sent << [ target, payload ]
        blob = Player.find(player.id).photo.blob
        stored << blob.service.exist?(blob.key)
      end
      patch player_path_in_admin, params: { player: { photo: } }
    end

    it "sends the photo" do
      expect(sent).to eq([ seat_message.call(game, 3, "Алиса", photo: photo_path) ])
    end

    it "sends it once the file can be read" do
      expect(stored).to eq([ true ])
    end
  end

  context "when the admin deletes the photo" do
    let(:player) { create(:player, :with_photo, name: "Алиса") }

    before do
      sent.clear
      delete "#{player_path_in_admin}/active_storage_attachments/photo/#{player.photo.attachment.id}",
             headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    it "deletes it" do
      expect(Player.find(player.id).photo).not_to be_attached
    end

    it "sends the player without a photo" do
      expect(sent).to eq([ seat_message.call(game, 3, "Алиса") ])
    end
  end

  context "when the player edits the profile" do
    let(:user) { create(:user, player:) }

    before do
      sign_in user
      patch profile_path, params: { player: { name: "Алиса Новая", photo: } }
    end

    it "sends the new name with the new photo" do
      expect(sent).to eq([ seat_message.call(game, 3, "Алиса Новая", photo: photo_path) ])
    end
  end

  context "when the admin renames a competition" do
    before { patch "/avo/resources/competitions/#{competition.slug}", params: { competition: { name: "Зима" } } }

    it "sends the name to the game in progress" do
      expect(sent).to eq([ [ game, { scope: "game", field: "competition", value: "Зима" } ] ])
    end
  end

  context "when the admin edits something else of a competition" do
    before { patch "/avo/resources/competitions/#{competition.slug}", params: { competition: { featured: "1" } } }

    it "saves it" do
      expect(competition.reload).to be_featured
    end

    it "sends nothing" do
      expect(sent).to be_empty
    end
  end

  context "when the admin renames the parent of the game's competition" do
    let(:parent) { create(:competition, name: "Сезон") }

    before do
      competition.update!(parent:)
      patch "/avo/resources/competitions/#{parent.slug}", params: { competition: { name: "Новый сезон" } }
    end

    it "sends nothing, as the overlay names only the competition itself" do
      expect(sent).to be_empty
    end
  end

  # The save is committed by then, so it must not look refused.
  context "when the broadcast fails" do
    let(:error) { ActiveRecord::StatementTimeout.new("locked") }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to).and_raise(error)
      allow(Sentry).to receive(:capture_exception)
    end

    context "with a player's profile saved" do
      let(:user) { create(:user, player:) }

      before do
        sign_in user
        patch profile_path, params: { player: { name: "Алиса Новая" } }
      end

      it "saves the profile as usual" do
        expect([ response.location, player.reload.name ]).to eq([ player_url(player), "Алиса Новая" ])
      end

      it "reports the error" do
        expect(Sentry).to have_received(:capture_exception).with(error).once
      end
    end

    context "with a photo deleted" do
      let(:player) { create(:player, :with_photo, name: "Алиса") }
      let!(:blob) { player.photo.blob }

      it "still has the file purged" do
        expect { player.photo.purge_later }.to have_enqueued_job(ActiveStorage::PurgeJob).with(blob)
      end
    end

    context "with a competition renamed" do
      before { patch "/avo/resources/competitions/#{competition.slug}", params: { competition: { name: "Зима" } } }

      it "saves it as usual" do
        expect([ response.status, competition.reload.name ]).to eq([ 302, "Зима" ])
      end

      it "reports the error" do
        expect(Sentry).to have_received(:capture_exception).with(error).once
      end
    end
  end
end
