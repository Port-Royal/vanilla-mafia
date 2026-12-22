module Music
  # Turns the code of an OAuth callback into a connected source. Reconnecting updates the same row (same user and
  # service); connecting another account of the service replaces it there, leaving the old account's playlists
  # unfollowed and its pending removals failed. Removals that waited for the reconnect of the same account become due,
  # for RetryRemovalsJob to pick up.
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
      previous_refresh_token = source.refresh_token
      source.assign_attributes(access_token: token.access_token, refresh_token: token.refresh_token,
                               access_token_expires_at: token.expires_at, scopes: token.scopes)
      account = @connector_class.new(source).account

      other_account = source.persisted? && source.account_id != account.account_id
      MusicSource.transaction do
        other_account ? replace_account(source) : resume_removals(source)
        source.update!(account_id: account.account_id, account_name: account.account_name, state: :active, last_error: nil)
      end
      revoke_previous(source, previous_refresh_token) if other_account
      source
    end

    private

    # The new account cannot edit the old account's playlists, so their pending removals end failed: the host removes
    # those tracks by hand.
    def replace_account(source)
      source.unfollow_playlists!
      now = Time.current
      MusicRemoval.pending.of_source(source)
                  .update_all(status: "failed", outcome: "account_replaced", completed_at: now, next_attempt_at: nil, updated_at: now)
    end

    def resume_removals(source)
      now = Time.current
      MusicRemoval.pending.of_source(source).where(next_attempt_at: nil).update_all(next_attempt_at: now, updated_at: now)
    end

    # Only the grant of a replaced account: Google revokes the whole grant of a user and client, so revoking the
    # previous token of the same account would revoke the new one too. Best effort, as on disconnect.
    def revoke_previous(source, refresh_token)
      @connector_class.oauth.revoke(refresh_token)
    rescue Connector::Error => e
      Rails.logger.warn({ event: "music.revoke_failed", source_id: source.id, service: source.service, code: e.code }.to_json)
    end
  end
end
