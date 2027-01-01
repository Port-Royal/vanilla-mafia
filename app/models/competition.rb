class Competition < ApplicationRecord
  KINDS = {
    season: "season", series: "series", minicup: "minicup",
    tournament: "tournament", round: "round", group: "group",
    fun_session: "fun_session"
  }.freeze

  enum :kind, KINDS, scopes: false

  belongs_to :parent, class_name: "Competition", optional: true
  has_many :children, class_name: "Competition", foreign_key: :parent_id, dependent: :destroy
  has_many :games, dependent: :restrict_with_error
  # An award is tied to the competition it was won in (the hall of fame ranks it by that season), so a competition with
  # awards stays until they are moved or removed. A news article stands on its own and only loses the link.
  has_many :player_awards, dependent: :restrict_with_error
  has_many :news, dependent: :nullify
  has_many :videos, -> { order(:position, :id) }, class_name: "CompetitionVideo", dependent: :destroy,
                                                  inverse_of: :competition

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :name, uniqueness: { scope: :parent_id }, if: :parent_id?
  validate :parent_is_not_self
  validate :parent_does_not_loop_back

  scope :featured, -> { where(featured: true) }
  scope :ordered, -> { order(position: :asc, id: :asc) }
  scope :roots, -> { where(parent_id: nil) }
  scope :running, -> { where(ended_on: nil) }
  scope :finished, -> { where.not(ended_on: nil) }
  scope :recently_finished, -> { finished.order(ended_on: :desc, id: :desc) }

  before_validation :generate_slug, if: -> { slug.blank? && name.present? }
  before_create :place_last, if: -> { position.nil? }
  # Prepended so the check runs before the children: :destroy above starts destroying the stages.
  before_destroy :refuse_if_subtree_has_records, prepend: true
  after_update_commit -> { BroadcastOverlayCompetitionService.call(competition: self) }, if: :saved_change_to_name?

  # The season of each given competition (see #season), by id. The competitions and all their parents come in one
  # query and are linked in memory, so #season walks them without a query per level.
  def self.seasons_by_id(ids)
    tree = unscoped.with_recursive(ancestry: ancestry_sql(ids)).where("competitions.id IN (SELECT id FROM ancestry)")
      .index_by(&:id)
    ActiveRecord::Associations::Preloader.new(records: tree.values, associations: :parent,
                                              available_records: tree.values).call
    ids.filter_map { |id| tree[id] }.to_h { |competition| [ competition.id, competition.season ] }
  end

  # The given ids and every parent above them. UNION (not UNION ALL, which Rails' array form of with_recursive builds)
  # drops rows already found, so a loop in saved rows ends the walk.
  def self.ancestry_sql(ids)
    seed = unscoped.where(id: ids).select(:id, :parent_id)
    step = unscoped.joins("INNER JOIN ancestry ON competitions.id = ancestry.parent_id").select(:id, :parent_id)
    Arel.sql("? UNION ?", seed.arel.ast, step.arel.ast)
  end
  private_class_method :ancestry_sql

  def to_param
    slug
  end

  # The kind a stage added under this competition gets: a season is split into series, every other kind into stages
  # of its own kind.
  def child_kind
    season? ? "series" : kind
  end

  # In rows saved with parents in a loop, the loop's member created first stands in as the root, so every competition
  # of that tree gets the same one wherever the walk starts.
  def root
    path = [ self, *parent_chain ]
    repeated = path.last.parent
    return path.last if repeated.nil?

    path.drop_while { |node| node.id != repeated.id }.min_by(&:id)
  end

  def ancestors
    parent_chain.reverse
  end

  # The season this competition belongs to: itself or the nearest season above it. A competition with no season above
  # it, such as a standalone tournament or series, stands as its own tree's season, so it falls back to the root.
  def season
    [ self, *parent_chain ].find(&:season?) || root
  end

  def subtree_ids
    self.class.connection.select_values(subtree_ids_sql)
  end

  private

  # Parents from the nearest up. The walk stops at a competition it has already passed, so rows saved in a loop
  # before the loop check existed can't hang a page.
  def parent_chain
    chain = []
    seen = Set[id]
    node = parent
    while node && seen.add?(node.id)
      chain << node
      node = node.parent
    end
    chain
  end

  # The stages under this competition are destroyed with it, and a stage with games or awards refuses, but Rails only
  # reports that the stage failed, not why, so the delete would be refused with no reason. The whole subtree is checked
  # first instead, to name what blocks the delete. The competition's own games and awards are left to its restrictions.
  def refuse_if_subtree_has_records
    stage_ids = subtree_ids - [ id ]
    blocking = { games: Game, player_awards: PlayerAward }.select { |_, model| model.exists?(competition_id: stage_ids) }
    return if blocking.empty?

    records = blocking.keys.map { |key| I18n.t(key, scope: "activerecord.errors.models.competition.stage_dependents") }
    errors.add(:base, :stages_have_dependents, records: records.to_sentence)
    throw :abort
  end

  # UNION (not UNION ALL) drops rows already found, so a loop in saved rows ends the recursion.
  def subtree_ids_sql
    sanitized_id = self.class.connection.quote(id)
    <<~SQL
      WITH RECURSIVE subtree AS (
        SELECT id FROM competitions WHERE id = #{sanitized_id}
        UNION
        SELECT c.id FROM competitions c
        INNER JOIN subtree s ON c.parent_id = s.id
      )
      SELECT id FROM subtree
    SQL
  end

  # A child's slug starts with its parent's, so stages named alike under different parents ("Серия 1" of every season)
  # still get distinct addresses.
  def generate_slug
    self.slug = parent ? "#{parent.slug}-#{name.parameterize}" : name.parameterize
  end

  # Last among the competitions with the same parent; without a parent, among the other root competitions.
  def place_last
    self.position = self.class.where(parent_id:).maximum(:position).to_i + 1
  end

  def parent_is_not_self
    if parent_id && parent_id == id
      errors.add(:parent_id, "cannot reference itself")
    end
  end

  # A parent whose own parents lead back here would make the tree a loop. Self-parenting is reported above.
  def parent_does_not_loop_back
    return if parent_id == id

    errors.add(:parent_id, :parent_loop) if parent_leads_back?
  end

  def parent_leads_back?
    seen = Set.new
    node = parent
    while node && seen.add?(node.id)
      return true if node.id == id

      node = node.parent
    end
    false
  end
end
