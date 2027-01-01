class Avo::Resources::Role < Avo::BaseResource
  def fields
    field :code, as: :id
    field :name, as: :text
    # Detaching clears the role in the database, past the record.
    field :game_participations, as: :has_many,
      after_attach: -> { BroadcastOverlayParticipationService.call(participation: record) },
      after_detach: -> { BroadcastOverlayParticipationService.call(participation: record, changed: %w[role_code]) }
  end
end
