# One scene of a BroadcastSceneSet: a full-screen page OBS shows as a browser source, with a background picture and
# texts whose placeholders ({competition}, {judges}, …) are filled from the competition the scene is shown for.
class BroadcastScene < ApplicationRecord
  SLUG_FORMAT = BroadcastSceneSet::SLUG_FORMAT
  TEXT_FIELDS = %i[title subtitle body].freeze
  BACKGROUND_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_BACKGROUND_SIZE = 10.megabytes

  belongs_to :broadcast_scene_set, inverse_of: :scenes
  has_one_attached :background

  normalizes :name, with: ->(value) { value.strip }
  normalizes :slug, with: ->(slug) { slug.strip.downcase }
  # Browsers send the line breaks of a text area as \r\n.
  normalizes(*TEXT_FIELDS, with: ->(text) { text.gsub("\r\n", "\n").strip.presence })

  validates :name, presence: true, uniqueness: { scope: :broadcast_scene_set_id }
  validates :slug, presence: true, uniqueness: { scope: :broadcast_scene_set_id }, format: { with: SLUG_FORMAT }
  validate :validate_background, if: -> { background.attached? }

  before_validation :generate_slug, if: -> { slug.blank? && name.present? }
  before_create :place_last, if: -> { position.nil? }

  def texts_for(competition)
    placeholders = BroadcastScenePlaceholders.new(competition)
    TEXT_FIELDS.index_with { |field| placeholders.call(public_send(field)) }
  end

  private

  # Unique within the set only, so every set can have its own "pereryv".
  def generate_slug
    base = CyrillicTransliterator.call(name).tr("_", "-").parameterize
    self.slug = base.presence || SecureRandom.hex(Sluggable::TAIL_BYTES)
  end

  def place_last
    self.position = self.class.where(broadcast_scene_set_id:).maximum(:position).to_i + 1
  end

  def validate_background
    errors.add(:background, :content_type) unless background.content_type.in?(BACKGROUND_CONTENT_TYPES)
    errors.add(:background, :file_size, count: MAX_BACKGROUND_SIZE / 1.megabyte) if background.byte_size > MAX_BACKGROUND_SIZE
  end
end
