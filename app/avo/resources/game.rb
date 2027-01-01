class Avo::Resources::Game < Avo::BaseResource
  self.title = :full_name
  self.default_view_type = :table
  self.find_record_method = -> {
    query.find_by(slug: id) || query.find(id)
  }

  self.search = {
    query: -> { query.where("LOWER(name) LIKE LOWER(?)", "%#{params[:q]}%") }
  }

  def fields
    field :id, as: :id
    field :competition, as: :belongs_to, required: true
    field :game_number, as: :number, required: true, sortable: true
    field :games_total, as: :number
    field :played_on, as: :date, sortable: true
    field :name, as: :text
    field :result, as: :select, enum: ::Game.results
    field :judge, as: :text
    # Attaching moves a participation here from its game; detaching deletes it.
    field :game_participations, as: :has_many,
      after_attach: -> { BroadcastOverlayParticipationService.call(participation: record) },
      after_detach: -> { BroadcastOverlayParticipationService.call(participation: record) }
  end

  def actions
    action Avo::Actions::EditProtocol
  end
end
