require "rails_helper"

RSpec.describe "Podcast::Feed" do
  let_it_be(:subscriber) { create(:user, :subscriber) }
  let_it_be(:token) { create(:podcast_feed_token, user: subscriber) }
  let_it_be(:published_episode) do
    create(:episode, title: "First Episode", description: "A great episode",
           status: "published", published_at: 1.day.ago)
  end
  let_it_be(:another_episode) do
    create(:episode, title: "Second Episode", description: "Another episode",
           status: "published", published_at: 1.hour.ago)
  end
  let_it_be(:draft_episode) { create(:episode, status: "draft") }
  let_it_be(:scheduled_future_episode) do
    create(:episode, title: "Future Scheduled Episode", description: "scheduled",
           status: "published", published_at: 1.day.from_now)
  end
  let_it_be(:published_without_timestamp_episode) do
    create(:episode, title: "No Timestamp Episode", description: "no ts",
           status: "published", published_at: nil)
  end

  describe "GET /podcast/feed.rss" do
    context "when token is missing" do
      it "returns unauthorized" do
        get "/podcast/feed.rss"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "when token is invalid" do
      it "returns unauthorized" do
        get "/podcast/feed.rss?token=invalid"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "when token is revoked" do
      let(:revoked_token) { create(:podcast_feed_token, user: create(:user, :subscriber), revoked_at: 1.day.ago) }

      it "returns unauthorized" do
        get "/podcast/feed.rss?token=#{revoked_token.token}"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "when the token owner is an admin without a subscriber grant" do
      let_it_be(:admin) { create(:user, :admin) }
      let_it_be(:admin_token) { create(:podcast_feed_token, user: admin) }

      it "returns ok" do
        get "/podcast/feed.rss?token=#{admin_token.token}"
        expect(response).to have_http_status(:ok)
      end
    end

    context "when the token owner has neither a subscriber nor an admin grant" do
      let(:owner) { create(:user, :subscriber) }
      let(:owner_token) { create(:podcast_feed_token, user: owner) }
      let(:subscriber_grant) { Grant.find_by!(code: "subscriber") }
      let(:judge_grant) { Grant.find_or_create_by!(code: "judge") }

      context "when an admin changed the subscriber grant to another grant" do
        before { UserGrant.find_by!(user: owner, grant: subscriber_grant).update!(grant: judge_grant) }

        it "returns unauthorized" do
          get "/podcast/feed.rss?token=#{owner_token.token}"
          expect(response).to have_http_status(:unauthorized)
        end
      end

      context "when the grants were reassigned without callbacks" do
        before { owner_token.user.grants = [ judge_grant ] }

        it "returns unauthorized" do
          get "/podcast/feed.rss?token=#{owner_token.token}"
          expect(response).to have_http_status(:unauthorized)
        end
      end

      context "when the subscriber grant was deleted from the association" do
        before { owner_token.user.grants.delete(subscriber_grant) }

        it "returns unauthorized" do
          get "/podcast/feed.rss?token=#{owner_token.token}"
          expect(response).to have_http_status(:unauthorized)
        end
      end

      context "when an admin without a subscriber grant lost the admin grant" do
        let(:owner) { create(:user, :admin) }

        before { owner_token.user.grants.delete(Grant.find_by!(code: "admin")) }

        it "returns unauthorized" do
          get "/podcast/feed.rss?token=#{owner_token.token}"
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end

    context "when token is valid" do
      it "returns success" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response).to have_http_status(:ok)
      end

      it "returns RSS content type" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.content_type).to include("application/rss+xml")
      end

      it "includes podcast title" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).to include("<title>Vanilla Mafia</title>")
      end

      it "includes podcast description" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).to include("<description>")
      end

      it "includes iTunes namespace" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).to include("xmlns:itunes")
      end

      it "includes published episodes" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).to include("First Episode")
        expect(response.body).to include("Second Episode")
      end

      it "excludes draft episodes" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).not_to include(draft_episode.title)
      end

      it "excludes episodes scheduled in the future" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).not_to include(scheduled_future_episode.title)
      end

      it "excludes published episodes with nil published_at" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).not_to include(published_without_timestamp_episode.title)
      end

      it "orders episodes by published_at descending" do
        get "/podcast/feed.rss?token=#{token.token}"
        first_pos = response.body.index("Second Episode")
        second_pos = response.body.index("First Episode")
        expect(first_pos).to be < second_pos
      end

      context "when podcast has a cover image" do
        before do
          podcast = Podcast.instance
          podcast.cover.attach(
            io: StringIO.new("fake-image"),
            filename: "cover.jpg",
            content_type: "image/jpeg"
          )
        end

        it "includes absolute URL in itunes:image href" do
          get "/podcast/feed.rss?token=#{token.token}"
          expect(response.body).to match(%r{<itunes:image href="https?://})
        end
      end

      it "includes episode pub dates" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).to include("<pubDate>")
      end

      it "includes episode descriptions" do
        get "/podcast/feed.rss?token=#{token.token}"
        expect(response.body).to include("A great episode")
      end

      context "when episode has duration" do
        let_it_be(:episode_with_duration) do
          create(:episode, title: "Duration Episode", status: "published",
                 published_at: 1.hour.ago, duration_seconds: 3661)
        end

        it "includes itunes:duration tag" do
          get "/podcast/feed.rss?token=#{token.token}"
          expect(response.body).to include("<itunes:duration>1:01:01</itunes:duration>")
        end
      end

      context "when episode has no duration" do
        it "does not include itunes:duration tag for episodes without duration" do
          get "/podcast/feed.rss?token=#{token.token}"
          # published_episode has no duration_seconds set
          expect(response.body).not_to include("<itunes:duration>")
        end
      end

      context "when episode has a cover image" do
        let_it_be(:episode_with_image) do
          episode = create(:episode, title: "Image Episode", status: "published", published_at: 1.hour.ago)
          episode.image.attach(
            io: StringIO.new("fake-image"),
            filename: "cover.jpg",
            content_type: "image/jpeg"
          )
          episode
        end

        it "includes itunes:image tag with absolute URL" do
          get "/podcast/feed.rss?token=#{token.token}"
          expect(response.body).to match(%r{<itunes:image href="https?://[^"]*cover\.jpg[^"]*"/>})
        end
      end

      context "when episode has no cover image" do
        it "does not include itunes:image tag in episode item" do
          get "/podcast/feed.rss?token=#{token.token}"
          # Extract just the item blocks (between <item> and </item>)
          items = response.body.scan(%r{<item>.*?</item>}m)
          items.each do |item|
            expect(item).not_to include("itunes:image")
          end
        end
      end

      context "when episode has audio" do
        let_it_be(:episode_with_audio) do
          episode = create(:episode, title: "Audio Episode", status: "published", published_at: 1.hour.ago)
          episode.audio.attach(
            io: StringIO.new("fake-audio"),
            filename: "episode.mp3",
            content_type: "audio/mpeg"
          )
          episode
        end

        it "includes token-authenticated audio URL in enclosure" do
          get "/podcast/feed.rss?token=#{token.token}"
          expect(response.body).to include("/podcast/episodes/#{episode_with_audio.id}/audio?token=#{token.token}")
        end
      end
    end
  end
end
