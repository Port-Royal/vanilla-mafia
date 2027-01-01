class Avo::Resources::Player < Avo::BaseResource
  self.title = :name
  self.default_view_type = :table
  self.find_record_method = -> {
    query.find_by(slug: id) || query.find(id)
  }

  self.search = {
    query: -> { query.where("LOWER(name) LIKE LOWER(?)", "%#{params[:q]}%") }
  }

  def fields
    field :id, as: :id
    field :name, as: :text, required: true, sortable: true
    field :comment, as: :textarea
    field :photo, as: :file
    field :user, as: :has_one
    field :game_participations, as: :has_many, after_attach: -> { BroadcastOverlayParticipationService.call(participation: record) }
    field :player_awards, as: :has_many
  end
end
