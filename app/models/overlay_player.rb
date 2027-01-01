# The player of a seat as the overlay shows them. The page is drawn and its updates are sent from here, so both name the
# same photo address.
class OverlayPlayer
  PHOTO_SIZE = [ 300, 400 ].freeze

  # The name and the photo go out in one message, so both are always of the same player. The overlay shows the name at
  # once, and the old photo until the new one has loaded. A player without a photo has none in the message, and the
  # overlay shows its default one.
  def self.payload(player)
    { field: "player_name", value: player.name, photo: photo_path(player) }.compact
  end

  # A path without a host: an update built outside a request has none, and the overlay then sees that the photo it shows
  # is the same one.
  def self.photo_path(player)
    return unless player.photo.attached?

    Rails.application.routes.url_helpers.rails_representation_url(player.photo.variant(resize_to_fill: PHOTO_SIZE), only_path: true)
  end
end
