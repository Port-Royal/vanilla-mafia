require "rails_helper"

RSpec.describe Music::YoutubeController, :youtube_oauth do
  let_it_be(:judge) { create(:user, :judge, player: create(:player)) }
  let_it_be(:plain) { create(:user, player: create(:player)) }

  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }
  let(:current_user) { judge }
  let(:music_panel) { edit_profile_path(anchor: "music") }
  let(:redirect_uri) { callback_profile_music_youtube_url }

  before { sign_in current_user }

  describe "POST /profile/music/youtube" do
    let(:location) { URI(response.location) }
    let(:query) { Rack::Utils.parse_query(location.query) }

    before { post profile_music_youtube_path }

    it "sends the judge to Google's consent page" do
      expect("#{location.host}#{location.path}").to eq("accounts.google.com/o/oauth2/v2/auth")
    end

    it "redirects with 303" do
      expect(response).to have_http_status(:see_other)
    end

    it "asks for an offline youtube grant with a fresh consent" do
      expect(query).to include(
        "client_id" => "client-1.apps.googleusercontent.com", "redirect_uri" => redirect_uri, "response_type" => "code",
        "scope" => "https://www.googleapis.com/auth/youtube", "access_type" => "offline", "prompt" => "consent"
      )
    end

    it "keeps the state in the session" do
      expect(session[:music_youtube_oauth_state]).to eq(query["state"])
    end

    it "makes the state unguessable: 32 random bytes" do
      expect(Base64.urlsafe_decode64(query["state"]).bytesize).to eq(32)
    end
  end

  describe "GET /profile/music/youtube/callback" do
    let(:state) { query_state_from_connect }
    let(:token_request) do
      stub_request(:post, "https://oauth2.googleapis.com/token")
        .with(body: hash_including("code" => "4/c", "grant_type" => "authorization_code", "redirect_uri" => redirect_uri))
    end
    let(:token_body) do
      { access_token: "ya29.new", expires_in: 3599, refresh_token: "1//r", scope: "https://www.googleapis.com/auth/youtube" }
    end
    let(:channel_request) do
      stub_request(:get, "https://www.googleapis.com/youtube/v3/channels?part=snippet&mine=true")
        .with(headers: { "Authorization" => "Bearer ya29.new" })
    end

    def expect_logged_failure(code)
      expect(Rails.logger).to have_received(:warn)
        .with({ event: "music.connect_failed", user_id: judge.id, service: "youtube", code: }.to_json)
    end

    def query_state_from_connect
      post profile_music_youtube_path
      Rack::Utils.parse_query(URI(response.location).query)["state"]
    end

    let(:token_response) { { status: 200, body: token_body.to_json } }
    let(:channel) { { id: "UCabc", snippet: { title: "Ведущий Иван" } } }

    before do
      token_request.to_return(token_response)
      channel_request.to_return(status: 200, body: { items: [ channel ] }.to_json)
    end

    context "when Google sends the code back with the state" do
      before { get callback_profile_music_youtube_path, params: { code: "4/c", state: } }

      it "connects the account" do
        expect(judge.music_sources.sole).to have_attributes(service: "youtube", account_id: "UCabc", refresh_token: "1//r")
      end

      it "redirects to the music panel" do
        expect(response).to redirect_to(music_panel)
      end

      it "asks to pick a playlist" do
        expect(flash[:notice]).to eq("YouTube подключён. Выберите плейлист.")
      end

      it "uses the state once" do
        expect(session[:music_youtube_oauth_state]).to be_nil
      end
    end

    context "when the state does not match" do
      before do
        state
        allow(Rails.logger).to receive(:warn)
        get callback_profile_music_youtube_path, params: { code: "4/c", state: "forged" }
      end

      it "logs the mismatch" do
        expect_logged_failure("state_mismatch")
      end

      it "connects nothing" do
        expect(judge.music_sources).to be_empty
      end

      it "does not exchange the code" do
        expect(token_request).not_to have_been_requested
      end

      it "says the connection failed" do
        expect(flash[:alert]).to eq("Не удалось подключить YouTube. Попробуйте ещё раз.")
      end

      it "redirects to the music panel" do
        expect(response).to redirect_to(music_panel)
      end

      it "drops the state" do
        expect(session[:music_youtube_oauth_state]).to be_nil
      end
    end

    context "without a state in the session" do
      before { get callback_profile_music_youtube_path, params: { code: "4/c", state: "anything" } }

      it "connects nothing" do
        expect(judge.music_sources).to be_empty
      end

      it "says the connection failed" do
        expect(flash[:alert]).to eq("Не удалось подключить YouTube. Попробуйте ещё раз.")
      end
    end

    context "without a state in the request" do
      before do
        state
        get callback_profile_music_youtube_path, params: { code: "4/c" }
      end

      it "connects nothing" do
        expect(judge.music_sources).to be_empty
      end

      it "says the connection failed" do
        expect(flash[:alert]).to eq("Не удалось подключить YouTube. Попробуйте ещё раз.")
      end
    end

    context "with an empty error next to the code" do
      before { get callback_profile_music_youtube_path, params: { code: "4/c", error: "", state: } }

      it "connects the account" do
        expect(judge.music_sources.sole.account_id).to eq("UCabc")
      end
    end

    context "with an empty code" do
      before { get callback_profile_music_youtube_path, params: { code: "", state: } }

      it "does not exchange it" do
        expect(token_request).not_to have_been_requested
      end
    end

    context "with a state that is not a string" do
      before do
        state
        get callback_profile_music_youtube_path, params: { code: "4/c", state: [ "x" ] }
      end

      it "says the connection failed" do
        expect(flash[:alert]).to eq("Не удалось подключить YouTube. Попробуйте ещё раз.")
      end
    end

    context "when the judge refused on Google's page" do
      before do
        state
        allow(Rails.logger).to receive(:warn)
        get callback_profile_music_youtube_path, params: { error: "access_denied", state: }
      end

      it "logs Google's error" do
        expect_logged_failure("access_denied")
      end

      it "connects nothing" do
        expect(token_request).not_to have_been_requested
      end

      it "says the connection failed" do
        expect(flash[:alert]).to eq("Не удалось подключить YouTube. Попробуйте ещё раз.")
      end
    end

    context "without a code" do
      before do
        state
        allow(Rails.logger).to receive(:warn)
        get callback_profile_music_youtube_path, params: { state: }
      end

      it "logs the missing code" do
        expect_logged_failure("no_code")
      end

      it "connects nothing" do
        expect(token_request).not_to have_been_requested
      end
    end

    context "when the code exchange fails" do
      let(:token_response) { { status: 400, body: { error: "invalid_grant" }.to_json } }

      before do
        state
        allow(Rails.logger).to receive(:warn)
        get callback_profile_music_youtube_path, params: { code: "4/c", state: }
      end

      it "logs the connector's error code" do
        expect_logged_failure("revoked")
      end

      it "connects nothing" do
        expect(judge.music_sources).to be_empty
      end

      it "says the connection failed" do
        expect(flash[:alert]).to eq("Не удалось подключить YouTube. Попробуйте ещё раз.")
      end

      it "redirects to the music panel" do
        expect(response).to redirect_to(music_panel)
      end
    end

    context "when the youtube scope was unticked" do
      let(:token_body) { super().merge(scope: "openid") }

      before { get callback_profile_music_youtube_path, params: { code: "4/c", state: } }

      it "connects nothing" do
        expect(judge.music_sources).to be_empty
      end

      it "says the connection failed" do
        expect(flash[:alert]).to eq("Не удалось подключить YouTube. Попробуйте ещё раз.")
      end
    end

    context "when saving the account breaks" do
      let(:channel) { { id: "", snippet: { title: "Без канала" } } }

      before { get callback_profile_music_youtube_path, params: { code: "4/c", state: } }

      it "does not pass it off as a refused connection" do
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context "when the source needed a reconnect" do
      let!(:source) { create(:music_source, :needs_reconnect, user: judge, account_id: "UCabc") }

      before { get callback_profile_music_youtube_path, params: { code: "4/c", state: } }

      it "makes it active again" do
        expect(source.reload).to have_attributes(state: "active", refresh_token: "1//r")
      end
    end

    context "with the request log captured" do
      let(:log) { StringIO.new }

      around do |example|
        original = ActionController::Base.logger
        ActionController::Base.logger = ActiveSupport::Logger.new(log)
        example.run
      ensure
        ActionController::Base.logger = original
      end

      before { get callback_profile_music_youtube_path, params: { code: "4/c", state: } }

      it "masks the code and state" do
        expect(log.string).to include("[FILTERED]")
      end

      it "keeps their values out of the log" do
        expect([ "4/c", "4%2Fc", state ].select { log.string.include?(it) }).to be_empty
      end
    end
  end

  describe "DELETE /profile/music/youtube" do
    let!(:source) { create(:music_source, user: judge, refresh_token: "1//r") }
    let!(:revoke) { stub_request(:post, "https://oauth2.googleapis.com/revoke").with(body: { token: "1//r" }).to_return(status: 200, body: "{}") }

    before { delete profile_music_youtube_path }

    it "revokes the grant at Google" do
      expect(revoke).to have_been_requested
    end

    it "deletes the source" do
      expect(MusicSource.exists?(source.id)).to be(false)
    end

    it "redirects to the music panel with 303" do
      expect(response).to redirect_to(music_panel).and(have_http_status(:see_other))
    end

    it "says YouTube is disconnected" do
      expect(flash[:notice]).to eq("YouTube отключён.")
    end
  end

  describe "DELETE /profile/music/youtube without a source" do
    before { delete profile_music_youtube_path }

    it "answers 404" do
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "DELETE /profile/music/youtube of another user" do
    let!(:foreign) { create(:music_source, user: plain) }

    before { delete profile_music_youtube_path }

    it "does not touch it" do
      expect(MusicSource.exists?(foreign.id)).to be(true)
    end
  end

  describe "access" do
    shared_examples "hidden music pages" do
      let!(:source) { create(:music_source, user: current_user) }

      it "answers 404 to connect" do
        post profile_music_youtube_path
        expect(response).to have_http_status(:not_found)
      end

      it "answers 404 to the callback" do
        get callback_profile_music_youtube_path, params: { code: "4/c", state: "s" }
        expect(response).to have_http_status(:not_found)
      end

      it "answers 404 to disconnect" do
        delete profile_music_youtube_path
        expect(response).to have_http_status(:not_found)
      end

      it "keeps the source on disconnect" do
        delete profile_music_youtube_path
        expect(MusicSource.exists?(source.id)).to be(true)
      end
    end

    context "when the user is not a judge" do
      let(:current_user) { plain }

      it_behaves_like "hidden music pages"
    end

    context "when the music_sync toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: false) }

      it_behaves_like "hidden music pages"
    end

    context "when the judge has no claimed player" do
      let(:current_user) { create(:user, :judge) }

      it_behaves_like "hidden music pages"
    end

    context "when not signed in" do
      before do
        sign_out judge
        post profile_music_youtube_path
      end

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "without the OAuth client configured" do
    around do |example|
      music = Rails.application.config.x.music
      music.youtube_client_id = nil
      example.run
    end

    it "answers 404 to connect" do
      post profile_music_youtube_path
      expect(response).to have_http_status(:not_found)
    end

    it "answers 404 to the callback" do
      get callback_profile_music_youtube_path, params: { code: "4/c", state: "s" }
      expect(response).to have_http_status(:not_found)
    end

    context "with a source" do
      let!(:source) { create(:music_source, user: judge) }

      before do
        stub_request(:post, "https://oauth2.googleapis.com/revoke").to_return(status: 200, body: "{}")
        delete profile_music_youtube_path
      end

      it "still disconnects" do
        expect(MusicSource.exists?(source.id)).to be(false)
      end
    end
  end
end
