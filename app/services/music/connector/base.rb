module Music
  module Connector
    # One subclass per service. A connector works on its MusicSource only: it refreshes and saves the access token
    # itself, and never reads other music tables.
    class Base
      REFRESH_MARGIN = 1.minute

      # Raised by a subclass's request on a 401: `authorized` refreshes once and calls again.
      class Unauthorized < StandardError; end

      def self.service = raise(NotImplementedError)
      def self.capabilities = raise(NotImplementedError)
      # The OAuth client: refresh(refresh_token) => Token, revoke(token).
      def self.oauth = raise(NotImplementedError)
      # The OAuth scope the connector needs.
      def self.scope = raise(NotImplementedError)
      # The public pages of a track and a playlist at the service, for the host.
      def self.track_url(_external_id) = raise(NotImplementedError)
      def self.playlist_url(_external_id) = raise(NotImplementedError)

      attr_reader :source

      def initialize(source)
        @source = source
      end

      # => [PlaylistRef], the account's own playlists, for the pick screen
      def list_playlists = raise(NotImplementedError)

      # read_playlist(external_id, known_durations: Set.new) => Snapshot, or raises. known_durations: external ids
      # whose duration the site already has; the connector may skip fetching them.
      def read_playlist(...) = raise(NotImplementedError)

      # => Account, the connected account, for the profile
      def account = raise(NotImplementedError)

      # track: key and item_ids. => RemoveResult, or raises
      def remove(playlist_external_id, track)
        raise Unsupported unless self.class.capabilities.remove

        remove_track(playlist_external_id, track)
      end

      def revoke
        self.class.oauth.revoke(source.refresh_token)
      end

      private

      # Removes every occurrence of the track; called only when the service can remove.
      def remove_track(...) = raise(NotImplementedError)

      # Yields a usable access token. A 401 (Unauthorized) gets one refresh and one more call; a second 401 means the
      # grant is gone.
      def authorized
        refresh! if access_token_expiring?
        begin
          yield source.access_token
        rescue Unauthorized
          refresh!
          begin
            yield source.access_token
          rescue Unauthorized
            raise Revoked, "unauthorized after a refresh"
          end
        end
      end

      def access_token_expiring?
        source.access_token.blank? || source.access_token_expires_at.nil? ||
          source.access_token_expires_at <= REFRESH_MARGIN.from_now
      end

      # A source not saved yet (during connect) keeps the new token in memory.
      def refresh!
        token = self.class.oauth.refresh(source.refresh_token)
        source.access_token = token.access_token
        source.access_token_expires_at = token.expires_at
        source.refresh_token = token.refresh_token if token.refresh_token.present?
        source.save! if source.persisted?
      end
    end
  end
end
