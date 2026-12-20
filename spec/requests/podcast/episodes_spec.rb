require "rails_helper"

RSpec.describe "Podcast::Episodes" do
  let_it_be(:subscriber) { create(:user, :subscriber) }
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:user) { create(:user) }
  let_it_be(:published_episode) do
    create(:episode, title: "First Episode", description: "A great episode",
           status: "published", published_at: 1.hour.ago)
  end
  let_it_be(:draft_episode) { create(:episode, status: "draft") }
  let_it_be(:scheduled_future_episode) do
    create(:episode, title: "Future Episode", status: "published", published_at: 1.day.from_now)
  end
  let_it_be(:published_without_timestamp_episode) do
    create(:episode, title: "No Timestamp Episode", status: "published", published_at: nil)
  end

  describe "GET /podcast/episodes" do
    context "when not signed in" do
      it "redirects to sign in" do
        get "/podcast/episodes"
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when signed in as regular user" do
      before { sign_in user }

      it "returns not found" do
        get "/podcast/episodes"
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when signed in as subscriber" do
      before { sign_in subscriber }

      it "returns success" do
        get "/podcast/episodes"
        expect(response).to have_http_status(:ok)
      end

      it "displays published episode titles" do
        get "/podcast/episodes"
        expect(response.body).to include(published_episode.title)
      end

      it "does not display draft episodes" do
        get "/podcast/episodes"
        expect(response.body).not_to include(draft_episode.title)
      end

      it "does not display episodes scheduled in the future" do
        get "/podcast/episodes"
        expect(response.body).not_to include(scheduled_future_episode.title)
      end

      it "does not display published episodes with nil published_at" do
        get "/podcast/episodes"
        expect(response.body).not_to include(published_without_timestamp_episode.title)
      end

      it "links to episode show page" do
        get "/podcast/episodes"
        expect(response.body).to include(podcast_episode_path(published_episode))
      end

      it "displays published_at date" do
        get "/podcast/episodes"
        expect(response.body).to include(DatetimeFormatter.call(published_episode.published_at, type: :datetime))
      end

      it "displays personal feed URL" do
        get "/podcast/episodes"
        token = subscriber.podcast_feed_token
        expect(response.body).to include(podcast_feed_url(format: :rss, token: token.token))
      end

      it "creates a feed token if user does not have one" do
        new_user = create(:user, :subscriber)
        sign_in new_user
        expect { get "/podcast/episodes" }.to change(PodcastFeedToken, :count).by(1)
      end

      it "reuses existing feed token" do
        create(:podcast_feed_token, user: subscriber)
        expect { get "/podcast/episodes" }.not_to change(PodcastFeedToken, :count)
      end

      context "when the existing feed token was revoked" do
        let!(:revoked_token) { create(:podcast_feed_token, user: subscriber, revoked_at: 1.day.ago) }
        let!(:revoked_value) { revoked_token.token }

        it "does not create a second feed token" do
          expect { get "/podcast/episodes" }.not_to change(PodcastFeedToken, :count)
        end

        it "reactivates the feed token" do
          get "/podcast/episodes"
          expect(revoked_token.reload.revoked_at).to be_nil
        end

        it "replaces the revoked token value" do
          get "/podcast/episodes"
          expect(revoked_token.reload.token).not_to eq(revoked_value)
        end

        it "displays a feed URL with the new token" do
          get "/podcast/episodes"
          expect(response.body).to include(podcast_feed_url(format: :rss, token: revoked_token.reload.token))
        end
      end

      context "when the subscriber grant is removed and restored" do
        let!(:returning_subscriber) { create(:user, :subscriber) }
        let(:subscriber_grant) { Grant.find_by!(code: "subscriber") }
        let!(:old_value) do
          sign_in returning_subscriber
          get "/podcast/episodes"
          returning_subscriber.reload.podcast_feed_token.token
        end
        let(:shown_value) { returning_subscriber.reload.podcast_feed_token.token }

        before do
          returning_subscriber.user_grants.find_by!(grant: subscriber_grant).destroy!
          returning_subscriber.user_grants.create!(grant: subscriber_grant)
          get "/podcast/episodes"
        end

        it "shows a feed URL with a new token" do
          expect(response.body).to include(podcast_feed_url(format: :rss, token: shown_value))
        end

        it "serves the feed for the token shown on the page" do
          get podcast_feed_path(format: :rss, token: shown_value)
          expect(response).to have_http_status(:ok)
        end

        it "rejects the old feed URL" do
          get podcast_feed_path(format: :rss, token: old_value)
          expect(response).to have_http_status(:unauthorized)
        end
      end

      context "when the existing feed token is active" do
        let!(:active_token) { create(:podcast_feed_token, user: subscriber) }
        let!(:active_value) { active_token.token }

        it "keeps the token value" do
          get "/podcast/episodes"
          expect(active_token.reload.token).to eq(active_value)
        end
      end

      it "includes copy button with clipboard controller" do
        get "/podcast/episodes"
        expect(response.body).to include('data-controller="clipboard"')
      end

      it "includes link to podcast feed help page" do
        get "/podcast/episodes"
        expect(response.body).to include(help_path(slug: "podcast-feed"))
      end
    end

    context "when signed in as a user without a grant who has a revoked token" do
      let!(:former_subscriber) { create(:user) }
      let!(:revoked_token) { create(:podcast_feed_token, user: former_subscriber, revoked_at: 1.day.ago) }
      let!(:revoked_value) { revoked_token.token }

      before do
        sign_in former_subscriber
        get "/podcast/episodes"
      end

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end

      it "leaves the token revoked" do
        expect(revoked_token.reload.revoked_at).to be_present
      end

      it "leaves the token value unchanged" do
        expect(revoked_token.reload.token).to eq(revoked_value)
      end
    end

    context "when signed in as admin with a revoked token" do
      let!(:revoked_token) { create(:podcast_feed_token, user: admin, revoked_at: 1.day.ago) }

      before do
        sign_in admin
        get "/podcast/episodes"
      end

      it "reactivates the feed token" do
        expect(revoked_token.reload.revoked_at).to be_nil
      end

      it "displays a feed URL with the reissued token" do
        expect(response.body).to include(podcast_feed_url(format: :rss, token: revoked_token.reload.token))
      end
    end

    context "when the first visit loses the race to create the token" do
      let!(:racing_subscriber) { create(:user, :subscriber) }
      let!(:existing) { create(:podcast_feed_token, user: racing_subscriber) }

      before do
        allow(PodcastFeedToken).to receive(:find_by).and_call_original
        # The first lookup misses; the lookup after the failed insert sees the row.
        allow(PodcastFeedToken).to receive(:find_by).with(user: racing_subscriber).and_return(nil, existing)
        sign_in racing_subscriber
      end

      it "returns success" do
        get "/podcast/episodes"
        expect(response).to have_http_status(:ok)
      end

      it "displays the feed URL of the token the other request created" do
        get "/podcast/episodes"
        expect(response.body).to include(podcast_feed_url(format: :rss, token: existing.token))
      end

      it "does not create a second token" do
        expect { get "/podcast/episodes" }.not_to change(PodcastFeedToken, :count)
      end
    end

    context "when signed in as admin" do
      before { sign_in admin }

      it "returns success" do
        get "/podcast/episodes"
        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "GET /podcast/episodes/:id" do
    context "when not signed in" do
      it "redirects to sign in" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when signed in as regular user" do
      before { sign_in user }

      it "returns not found" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when signed in as subscriber" do
      before { sign_in subscriber }

      it "returns success for published episode" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response).to have_http_status(:ok)
      end

      it "returns not found for episode scheduled in the future" do
        get "/podcast/episodes/#{scheduled_future_episode.id}"
        expect(response).to have_http_status(:not_found)
      end

      it "returns not found for published episode with nil published_at" do
        get "/podcast/episodes/#{published_without_timestamp_episode.id}"
        expect(response).to have_http_status(:not_found)
      end

      it "displays the episode title" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response.body).to include(published_episode.title)
      end

      it "displays the episode description" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response.body).to include(published_episode.description)
      end

      it "preserves line breaks in episode description" do
        episode = create(:episode, title: "Multiline", description: "Line one\nLine two",
                         status: "published", published_at: 1.hour.ago)
        get "/podcast/episodes/#{episode.id}"
        expect(response.body).to include("<br")
      end

      it "displays published_at date" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response.body).to include(DatetimeFormatter.call(published_episode.published_at, type: :datetime))
      end

      it "shows placeholder when no audio attached" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response.body).to include("audio-player-placeholder")
      end

      it "links back to episodes list" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response.body).to include(podcast_episodes_path)
      end

      context "when episode has audio" do
        let(:episode_with_audio) do
          episode = create(:episode, title: "Audio Episode", status: "published", published_at: 1.hour.ago)
          episode.audio.attach(
            io: StringIO.new("fake-audio"),
            filename: "episode.mp3",
            content_type: "audio/mpeg"
          )
          episode
        end

        it "renders the audio player with Stimulus controller" do
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).to include('data-controller="audio-player"')
        end

        it "includes saved position value" do
          create(:playback_position, user: subscriber, episode: episode_with_audio, position_seconds: 90)
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).to include('data-audio-player-saved-position-value="90"')
        end

        it "defaults saved position to zero" do
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).to include('data-audio-player-saved-position-value="0"')
        end

        it "includes speed control button" do
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).to include('data-audio-player-target="speedButton"')
        end

        it "renders progress bar with slider role" do
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).to include('role="slider"')
        end

        it "includes episode title value for media session" do
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).to include('data-audio-player-episode-title-value="Audio Episode"')
        end

        it "includes position URL for auto-save" do
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).to include("data-audio-player-position-url-value=\"#{podcast_episode_position_path(episode_with_audio)}\"")
        end

        it "does not show placeholder" do
          get "/podcast/episodes/#{episode_with_audio.id}"
          expect(response.body).not_to include("audio-player-placeholder")
        end

        context "with the player controls" do
          let(:player) { Nokogiri::HTML(response.body).at_css("[data-controller='audio-player']") }

          before { get "/podcast/episodes/#{episode_with_audio.id}" }

          it "labels the play button from the locale" do
            expect(player.at_css("[data-audio-player-target='playButton']")["aria-label"]).to eq(I18n.t("podcast.episodes.show.play"))
          end

          it "labels the speed button from the locale" do
            expect(player.at_css("[data-audio-player-target='speedButton']")["aria-label"]).to eq(I18n.t("podcast.episodes.show.playback_speed"))
          end

          it "passes the play label to the controller" do
            expect(player["data-audio-player-play-label-value"]).to eq(I18n.t("podcast.episodes.show.play"))
          end

          it "passes the pause label to the controller" do
            expect(player["data-audio-player-pause-label-value"]).to eq(I18n.t("podcast.episodes.show.pause"))
          end
        end
      end

      it "defaults saved position to zero on placeholder when no audio" do
        get "/podcast/episodes/#{published_episode.id}"
        expect(response.body).to include('data-saved-position="0"')
      end

      it "includes saved position on placeholder when no audio" do
        create(:playback_position, user: subscriber, episode: published_episode, position_seconds: 90)
        get "/podcast/episodes/#{published_episode.id}"
        expect(response.body).to include('data-saved-position="90"')
      end
    end
  end
end
