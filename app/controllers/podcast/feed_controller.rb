class Podcast::FeedController < ApplicationController
  skip_before_action :verify_authenticity_token
  include PodcastFeedTokenAuthentication

  def show
    @podcast = Podcast.instance
    @episodes = Episode.visible.recent.includes(:audio_attachment, :image_attachment)
    @token = params[:token]
    render formats: :rss
  end
end
