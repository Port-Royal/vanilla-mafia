# Broadcast scene sets for admins: the sets grouped by theme and competition kind, and a set's scenes with live previews
# and the links to paste into OBS. The sets themselves are edited in Avo.
class Admin::BroadcastSceneSetsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_admin!

  def index
    @sets_by_theme = BroadcastSceneSet.includes(:competition, :scenes).by_theme_and_kind
  end

  def show
    @scene_set = BroadcastSceneSet.find_by!(slug: params[:slug])
    @scenes = @scene_set.scenes
    @competitions = competitions_for(@scene_set)
    @competition_slug = params[:competition].presence
  end

  private

  def competitions_for(scene_set)
    scope = Competition.ordered
    scene_set.competition_kind ? scope.where(kind: scene_set.competition_kind) : scope
  end

  def require_admin!
    head :not_found unless current_user.admin?
  end
end
