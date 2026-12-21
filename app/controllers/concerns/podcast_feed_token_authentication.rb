# Feed and audio URLs carry the token in place of a session. Revocation in
# UserGrant callbacks misses grant edits and join rows removed without
# callbacks, so the owner's access is checked on every request.
module PodcastFeedTokenAuthentication
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_via_token!
  end

  private

  def authenticate_via_token!
    token = PodcastFeedToken.active.find_by(token: params[:token])
    head :unauthorized unless token && token.user.podcast_access?
  end
end
