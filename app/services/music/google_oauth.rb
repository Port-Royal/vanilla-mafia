require "json"

module Music
  # Google's OAuth 2.0 web-server flow for the YouTube connector: the consent URL, the code exchange, refresh and
  # revoke. The client comes from credentials `music.youtube`; without it the connect flow is off.
  class GoogleOauth
    AUTHORIZE_URL = "https://accounts.google.com/o/oauth2/v2/auth".freeze
    TOKEN_URI = URI("https://oauth2.googleapis.com/token").freeze
    REVOKE_URI = URI("https://oauth2.googleapis.com/revoke").freeze

    attr_reader :client_id, :client_secret

    def initialize(client_id: Rails.application.config.x.music.youtube_client_id,
                   client_secret: Rails.application.config.x.music.youtube_client_secret)
      @client_id = client_id
      @client_secret = client_secret
    end

    def configured?
      client_id.present? && client_secret.present?
    end

    # access_type=offline and prompt=consent make Google hand out a refresh token on every connect, also on a reconnect.
    def authorization_url(state:, redirect_uri:, scope:)
      query = { client_id:, redirect_uri:, response_type: "code", scope:, access_type: "offline", prompt: "consent", state: }
      "#{AUTHORIZE_URL}?#{URI.encode_www_form(query)}"
    end

    def exchange_code(code, redirect_uri:)
      token_from(post_token(code:, redirect_uri:, grant_type: "authorization_code"))
    end

    def refresh(refresh_token)
      token_from(post_token(refresh_token:, grant_type: "refresh_token"))
    end

    # True when the token is revoked now or was invalid already.
    def revoke(token)
      response = Http.post_form(REVOKE_URI, token:)
      return true if response.is_a?(Net::HTTPSuccess)

      error = parse_error(response)
      return true if error.code == "invalid_token"

      raise error
    end

    private

    def post_token(params)
      response = Http.post_form(TOKEN_URI, params.merge(client_id:, client_secret:))
      raise parse_error(response) unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    rescue JSON::ParserError
      raise Connector::Transient.new("unreadable token response", code: "invalid_response")
    end

    def parse_error(response)
      return Connector::Transient.new("HTTP #{response.code}") if response.is_a?(Net::HTTPServerError)

      body = JSON.parse(response.body)
      return Connector::Revoked.new(body["error_description"]) if body["error"] == "invalid_grant"

      Connector::Error.new(body["error_description"], code: body["error"])
    rescue JSON::ParserError
      Connector::Error.new("HTTP #{response.code}", code: "oauth_error")
    end

    def token_from(body)
      Connector::Token.new(
        access_token: body.fetch("access_token"),
        refresh_token: body["refresh_token"],
        expires_at: Time.current + body.fetch("expires_in").to_i.seconds,
        scopes: body["scope"].to_s
      )
    rescue KeyError
      raise Connector::Transient.new("incomplete token response", code: "invalid_response")
    end
  end
end
