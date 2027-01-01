# This controller has been generated to enable Rails' resource routes.
# More information on https://docs.avohq.io/3.0/controllers.html
class Avo::GamesController < Avo::ResourcesController
  # Avo fills @record with the submitted values before the action runs, so the state to compare with is read again.
  def update
    @game_before_update = Game.find(@record.id)
    super
  end

  private

  # Avo calls this only after a successful save. The result changes here without a journal write, as on the protocol form.
  def update_success_action
    BroadcastGameStateService.call(
      game: @record, was_in_progress: @game_before_update.in_progress?, roles_were_public: @game_before_update.roles_public?
    )
    super
  end
end
