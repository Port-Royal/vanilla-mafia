class Podcast::EpisodesController < ApplicationController
  include RequireSubscriber

  def index
    @pagy, @episodes = pagy(Episode.visible.recent)
    @feed_token = current_user.podcast_feed_token || current_user.create_podcast_feed_token!
    # A token revoked when the subscriber grant was removed must not come back
    # as-is once the grant is restored: the feed endpoints reject it.
    @feed_token.reissue! if @feed_token.revoked?
  end

  def show
    @episode = Episode.visible.find(params[:id])
    playback = PlaybackPosition.find_by(user: current_user, episode: @episode)
    @saved_position = playback ? playback.position_seconds : 0
    @saved_speed = playback ? playback.playback_speed : 1.0
  end
end
