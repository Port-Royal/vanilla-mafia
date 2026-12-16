# A set of OBS scenes for live broadcasts, loaded by OBS from the site instead of local files. Sets are grouped by a
# free-text theme ("Зимний сезон") and by the kind of competition they are made for; a set bound to a competition fills
# the scenes' placeholders from it.
class BroadcastSceneSet < ApplicationRecord
  include Sluggable
  slug_source :name

  SLUG_FORMAT = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/
  # Avo's own pages for this resource sit at these paths, so a set there could not be opened in the admin.
  RESERVED_SLUGS = %w[new edit].freeze
  # Sets for any kind come first, then the kinds in the order competitions list them.
  KIND_ORDER = [ nil, *Competition::KINDS.values ].freeze

  belongs_to :competition, optional: true
  has_many :scenes, -> { order(:position, :id) }, class_name: "BroadcastScene", dependent: :destroy,
                                                  inverse_of: :broadcast_scene_set

  normalizes :name, :theme, with: ->(value) { value.strip }
  normalizes :slug, with: ->(slug) { slug.strip.downcase }
  normalizes :competition_kind, with: ->(kind) { kind.presence }

  validates :name, :theme, presence: true
  validates :slug, format: { with: SLUG_FORMAT }, exclusion: { in: RESERVED_SLUGS }
  validates :competition_kind, inclusion: { in: Competition::KINDS.values }, allow_nil: true
  validate :competition_is_of_kind

  # { theme => { kind => [sets] } }: themes in alphabetical order, kinds in KIND_ORDER, sets by position.
  def self.by_theme_and_kind
    order(:theme, :position, :id).group_by(&:theme).transform_values do |sets|
      sets.group_by(&:competition_kind).sort_by { |kind, _| KIND_ORDER.index(kind) }.to_h
    end
  end

  def kind_label
    return self.class.human_attribute_name(:any_kind) if competition_kind.nil?

    I18n.t("activerecord.attributes.competition.kinds.#{competition_kind}")
  end

  private

  def competition_is_of_kind
    return if competition_kind.nil? || competition.nil? || competition.kind == competition_kind

    errors.add(:competition, :kind_mismatch, kind: kind_label)
  end

  # Sluggable keeps underscores, which SLUG_FORMAT rejects, and may land on a reserved slug.
  def slug_base
    base = super.tr("_", "-").parameterize.presence || SecureRandom.hex(Sluggable::TAIL_BYTES)
    RESERVED_SLUGS.include?(base) ? "#{base}-scenes" : base
  end
end
