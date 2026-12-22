require "rails_helper"

RSpec.describe Music::YoutubePlaylistsController do
  let_it_be(:judge) { create(:user, :judge, player: create(:player)) }

  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }
  let!(:source) { create(:music_source, user: judge, access_token: "ya29.live", access_token_expires_at: 1.hour.from_now) }
  let(:current_user) { judge }
  let(:music_panel) { edit_profile_path(anchor: "music") }
  let(:list_request) do
    stub_request(:get, "https://www.googleapis.com/youtube/v3/playlists?part=snippet,contentDetails&mine=true&maxResults=50")
      .with(headers: { "Authorization" => "Bearer ya29.live" })
  end
  let(:list_response) do
    { status: 200, body: { items: [
      { id: "PL1", snippet: { title: "Вечер мафии" }, contentDetails: { itemCount: 142 } },
      { id: "PL2", snippet: { title: "Фон для ночи" }, contentDetails: { itemCount: 37 } }
    ] }.to_json }
  end
  let(:pick) { patch profile_music_youtube_playlist_path, params: { external_id: "PL2" } }

  before do
    sign_in current_user
    list_request.to_return(list_response)
  end

  describe "PATCH /profile/music/youtube/playlist" do
    context "with a playlist of the account" do
      before { pick }

      it "follows it" do
        expect(source.reload.followed_playlist).to have_attributes(external_id: "PL2", title: "Фон для ночи")
      end

      it "redirects to the music panel with 303" do
        expect(response).to redirect_to(music_panel).and(have_http_status(:see_other))
      end

      it "names the playlist and the first sync" do
        expect(flash[:notice]).to eq("Плейлист «Фон для ночи» выбран. Первая синхронизация — в течение 20 минут.")
      end
    end

    context "when another playlist was followed" do
      let!(:followed) { create(:music_playlist, music_source: source, external_id: "PL1") }

      before { pick }

      it "unfollows it" do
        expect(followed.reload.unfollowed_at).to be_present
      end
    end

    context "with a playlist the account does not have" do
      let(:pick) { patch profile_music_youtube_playlist_path, params: { external_id: "PLforeign" } }

      before { pick }

      it "follows nothing" do
        expect(source.music_playlists).to be_empty
      end

      it "says the playlist was not found" do
        expect(flash[:alert]).to eq("Плейлист не найден в этом аккаунте. Обновите страницу и выберите снова.")
      end

      it "redirects to the music panel with 303" do
        expect(response).to redirect_to(music_panel).and(have_http_status(:see_other))
      end
    end

    context "without a playlist id" do
      before { patch profile_music_youtube_playlist_path }

      it "answers 400" do
        expect(response).to have_http_status(:bad_request)
      end
    end

    context "when Google refuses the grant" do
      before do
        source.update!(access_token_expires_at: nil)
        stub_request(:post, "https://oauth2.googleapis.com/token").to_return(status: 400, body: { error: "invalid_grant" }.to_json)
        pick
      end

      it "marks the source for a reconnect" do
        expect(source.reload).to have_attributes(state: "needs_reconnect", last_error: "revoked")
      end

      it "follows nothing" do
        expect(source.music_playlists).to be_empty
      end

      it "redirects to the music panel with 303" do
        expect(response).to redirect_to(music_panel).and(have_http_status(:see_other))
      end

      it "explains that the access was lost" do
        expect(flash[:alert]).to eq("Google больше не принимает доступ сайта. Переподключите YouTube.")
      end
    end

    context "when YouTube fails" do
      let(:list_response) { { status: 503, body: "" } }

      before { pick }

      it "keeps the source active" do
        expect(source.reload).to be_active
      end

      it "says YouTube did not answer" do
        expect(flash[:alert]).to eq("YouTube не ответил. Попробуйте ещё раз.")
      end

      it "redirects to the music panel with 303" do
        expect(response).to redirect_to(music_panel).and(have_http_status(:see_other))
      end
    end

    context "without a source" do
      before do
        source.destroy!
        pick
      end

      it "answers 404" do
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: false) }

      before { pick }

      it "answers 404" do
        expect(response).to have_http_status(:not_found)
      end

      it "does not call YouTube" do
        expect(list_request).not_to have_been_requested
      end
    end

    context "when the user is not a judge" do
      let(:current_user) { create(:user, player: create(:player)) }

      before { pick }

      it "answers 404" do
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
