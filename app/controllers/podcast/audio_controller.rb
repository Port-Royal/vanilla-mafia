class Podcast::AudioController < ApplicationController
  skip_before_action :verify_authenticity_token
  include PodcastFeedTokenAuthentication

  def show
    episode = Episode.visible.find_by(id: params[:episode_id])
    return head(:not_found) unless episode
    return head(:not_found) unless episode.audio.attached?

    redirect_to rails_blob_url(episode.audio, disposition: :inline), allow_other_host: true
  end
end
