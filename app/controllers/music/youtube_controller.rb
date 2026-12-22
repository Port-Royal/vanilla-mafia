module Music
  # Connects a YouTube account through Google's OAuth code flow and disconnects it. `state` is checked against the
  # session; the callback's `code` and `state` are filtered out of the logs (config/initializers/filter_parameter_logging.rb).
  class YoutubeController < BaseController
    OAUTH_STATE_KEY = :music_youtube_oauth_state

    before_action :require_oauth_client!, only: %i[create callback]

    def create
      state = SecureRandom.urlsafe_base64(32)
      session[OAUTH_STATE_KEY] = state
      url = oauth.authorization_url(state:, redirect_uri: callback_profile_music_youtube_url, scope: Connector::Youtube.scope)
      redirect_to url, allow_other_host: true, status: :see_other
    end

    def callback
      expected_state = session.delete(OAUTH_STATE_KEY)
      return connect_failed("state_mismatch") unless state_matches?(expected_state)
      return connect_failed(params[:error]) if params[:error].present?
      return connect_failed("no_code") if params[:code].blank?

      ConnectService.call(user: current_user, connector_class: Connector::Youtube, code: params[:code],
                          redirect_uri: callback_profile_music_youtube_url)
      redirect_to music_panel_path, notice: t("music.flash.connected")
    rescue Connector::Error => e
      connect_failed(e.code)
    end

    def destroy
      DisconnectService.call(youtube_source)
      redirect_to music_panel_path, notice: t("music.flash.disconnected"), status: :see_other
    end

    private

    def oauth
      @oauth ||= Connector::Youtube.oauth
    end

    def require_oauth_client!
      head :not_found unless oauth.configured?
    end

    def state_matches?(expected_state)
      expected_state.present? && params[:state].is_a?(String) &&
        ActiveSupport::SecurityUtils.secure_compare(expected_state, params[:state])
    end

    def connect_failed(code)
      Rails.logger.warn({ event: "music.connect_failed", user_id: current_user.id, service: "youtube", code: }.to_json)
      redirect_to music_panel_path, alert: t("music.flash.connect_failed")
    end
  end
end
