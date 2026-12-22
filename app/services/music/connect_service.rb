module Music
  # Turns the code of an OAuth callback into a connected source. Reconnecting updates the same row (same user and
  # service); connecting another account of the service replaces it there, leaving the old account's playlists
  # unfollowed.
  class ConnectService
    def self.call(...) = new(...).call

    def initialize(user:, connector_class:, code:, redirect_uri:)
      @user = user
      @connector_class = connector_class
      @code = code
      @redirect_uri = redirect_uri
    end

    def call
      token = @connector_class.oauth.exchange_code(@code, redirect_uri: @redirect_uri)
      # Google's consent screen lets the user untick a scope.
      raise Connector::Error.new("scope not granted", code: "scope_missing") unless token.scopes.split.include?(@connector_class.scope)
      raise Connector::Error.new("no refresh token", code: "no_refresh_token") if token.refresh_token.blank?

      source = @user.music_sources.find_or_initialize_by(service: @connector_class.service)
      source.assign_attributes(access_token: token.access_token, refresh_token: token.refresh_token,
                               access_token_expires_at: token.expires_at, scopes: token.scopes)
      account = @connector_class.new(source).account

      MusicSource.transaction do
        source.unfollow_playlists! if source.account_id != account.account_id
        source.update!(account_id: account.account_id, account_name: account.account_name, state: :active, last_error: nil)
      end
      source
    end
  end
end
