class Avo::Resources::Award < Avo::BaseResource
  self.title = :title
  self.default_view_type = :table

  self.search = {
    query: -> { query.where("LOWER(title) LIKE LOWER(?)", "%#{params[:q]}%") }
  }

  self.index_query = -> {
    query.order(staff: :asc, position: :asc, id: :asc)
  }

  def fields
    field :id, as: :id
    field :title, as: :text, required: true, sortable: true
    field :description, as: :textarea
    field :staff, as: :boolean, sortable: true
    # Gold and silver awards lead the hall of fame; the position orders awards within a tier.
    field :tier, as: :select, options: -> { ::Award.tiers.to_h { |tier, _| [ I18n.t("activerecord.attributes.award.tiers.#{tier}"), tier ] } }
    # Next place among regular awards, the tier the form starts with; picking another tier doesn't refill it.
    field :position, as: :number, sortable: true, default: -> { Award.regular.maximum(:position).to_i + 1 }
    field :icon, as: :file
    field :player_awards, as: :has_many
  end
end
