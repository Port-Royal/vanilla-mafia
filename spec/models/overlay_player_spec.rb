require "rails_helper"

RSpec.describe OverlayPlayer do
  let_it_be(:without_photo) { create(:player, name: "Без фото") }
  let_it_be(:with_photo) { create(:player, :with_photo, name: "С фото") }

  describe ".photo_path" do
    it "is nil without a photo" do
      expect(described_class.photo_path(without_photo)).to be_nil
    end

    it "is the path of the tile-sized photo, with no host" do
      expect(described_class.photo_path(with_photo)).to match(%r{\A/rails/active_storage/representations/redirect/[^/]+/[^/]+/selfie\.jpg\z})
    end

    it "is the same every time" do
      expect(described_class.photo_path(Player.find(with_photo.id))).to eq(described_class.photo_path(with_photo))
    end

    it "crops the photo to the tile's proportions" do
      variation = described_class.photo_path(with_photo).split("/")[-2]

      expect(ActiveStorage::Variation.decode(variation).transformations).to include(resize_to_fill: [ 300, 400 ])
    end
  end

  describe ".payload" do
    it "names the player and the photo" do
      expect(described_class.payload(with_photo))
        .to eq({ field: "player_name", value: "С фото", photo: described_class.photo_path(with_photo) })
    end

    it "has no photo for a player without one" do
      expect(described_class.payload(without_photo)).to eq({ field: "player_name", value: "Без фото" })
    end
  end
end
