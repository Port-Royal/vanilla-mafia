# This controller has been generated to enable Rails' resource routes.
# More information on https://docs.avohq.io/3.0/controllers.html
class Avo::GameParticipationsController < Avo::ResourcesController
  private

  # Avo calls these only after a successful save or delete.
  def create_success_action
    BroadcastOverlayParticipationService.call(participation: @record)
    super
  end

  def update_success_action
    BroadcastOverlayParticipationService.call(participation: @record)
    super
  end

  def destroy_success_action
    BroadcastOverlayParticipationService.call(participation: @record)
    super
  end
end
