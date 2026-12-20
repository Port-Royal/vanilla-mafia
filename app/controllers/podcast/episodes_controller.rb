class Podcast::EpisodesController < ApplicationController
  include RequireSubscriber

  def index
    @pagy, @episodes = pagy(Episode.visible.recent)
    @feed_token = PodcastFeedToken.find_or_create_for!(current_user)
    # Restoring the subscriber grant reissues the token (UserGrant callback).
    # This covers the rest: admins, who reach the page without that grant, and
    # rows revoked before the callback existed. The feed endpoints reject a
    # revoked token, so the page must never show one.
    @feed_token.reissue! if @feed_token.revoked?
  end

  def show
    @episode = Episode.visible.find(params[:id])
    playback = PlaybackPosition.find_by(user: current_user, episode: @episode)
    @saved_position = playback ? playback.position_seconds : 0
    @saved_speed = playback ? playback.playback_speed : 1.0
  end
end
