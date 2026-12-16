# A broadcast scene as an OBS browser source. Open to everyone like the overlays, since OBS cannot sign in.
# ?competition=<slug> shows the scene for another competition than its set's, so one themed set serves every stage.
class BroadcastScenesController < ApplicationController
  layout "overlay"

  # The admin overview previews the scenes in frames; every other page keeps the global frame-ancestors 'none'.
  content_security_policy do |policy|
    policy.frame_ancestors :self
  end

  def show
    scene_set = BroadcastSceneSet.find_by!(slug: params[:set_slug])
    @scene = scene_set.scenes.find_by!(slug: params[:scene_slug])
    @texts = @scene.texts_for(competition_for(scene_set))
  end

  private

  def competition_for(scene_set)
    return scene_set.competition if params[:competition].blank?

    Competition.find_by!(slug: params[:competition])
  end
end
