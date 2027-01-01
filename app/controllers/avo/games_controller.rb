# This controller has been generated to enable Rails' resource routes.
# More information on https://docs.avohq.io/3.0/controllers.html
class Avo::GamesController < Avo::ResourcesController
  private

  # Avo calls this only after a successful save. The result changes here without a journal write, as on the protocol form.
  def update_success_action
    BroadcastGameStateService.call(game: @record)
    super
    BroadcastOverlayGameFieldsService.call(game: @record)
  end
end
