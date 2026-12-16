# The broadcast settings every table shares, kept in one row that the database allows no second of: the style the
# scenes are drawn in, the club's details they print, the start time, and the competition they name while no game is on
# at a table.
class BroadcastSetting < ApplicationRecord
  IMAGE_CONTENT_TYPES = %w[image/png image/jpeg image/webp image/svg+xml].freeze
  MAX_IMAGE_SIZE = 5.megabytes
  IMAGES = %i[logo telegram_qr].freeze

  belongs_to :active_style, class_name: "BroadcastStyle", optional: true
  belongs_to :competition, optional: true

  has_one_attached :logo
  has_one_attached :telegram_qr

  attribute :remove_logo, :boolean, default: false
  attribute :remove_telegram_qr, :boolean, default: false

  validate :images_are_usable

  after_save :remove_images

  # The saved row, or blank settings while nothing is saved yet: a public scene never writes one.
  def self.current
    first || new
  end

  # The saved row, written first when there is none yet. Two first saves at once both end up with the one row.
  def self.instance
    create_or_find_by!(singleton: true)
  end

  def style
    active_style || BroadcastStyle.fallback_style
  end

  private

  def images_are_usable
    IMAGES.each do |name|
      image = public_send(name)
      next unless image.attached?

      errors.add(name, :content_type) unless image.content_type.in?(IMAGE_CONTENT_TYPES)
      errors.add(name, :file_size, count: MAX_IMAGE_SIZE / 1.megabyte) if image.byte_size > MAX_IMAGE_SIZE
    end
  end

  # A new image uploaded with the box ticked wins over the removal.
  def remove_images
    IMAGES.each do |name|
      next if attachment_changes.key?(name.to_s)

      public_send(name).purge_later if public_send(:"remove_#{name}")
    end
  end
end
