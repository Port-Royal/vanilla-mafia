module Music
  # What the music panel of the profile shows: the YouTube source, its state, and the account's playlists for the
  # picker. `build` answers nil when the panel is hidden: no music access, or nothing to show because the OAuth client
  # is not configured and nothing is connected.
  class ProfilePanel
    attr_reader :source, :playlists, :playlists_error

    def self.build(user)
      return unless user.music_sync_access?

      oauth = Connector::Youtube.oauth
      source = user.music_sources.includes(:followed_playlist).find_by(service: Connector::Youtube.service)
      return unless source || oauth.configured?

      new(source:, connect_available: oauth.configured?).tap(&:load_playlists)
    end

    def initialize(source:, connect_available:)
      @source = source
      @connect_available = connect_available
      @playlists = []
    end

    def connect_available? = @connect_available

    # :disconnected, :pick (connected, nothing followed), :followed or :needs_reconnect
    def state
      return :disconnected unless source
      return :needs_reconnect if source.needs_reconnect?

      followed_playlist ? :followed : :pick
    end

    def followed_playlist
      source.followed_playlist
    end

    # The playlists to pick from: all of them, or all but the followed one.
    def choices
      return playlists unless state == :followed

      playlists.reject { |playlist| playlist.external_id == followed_playlist.external_id }
    end

    # A Revoked answer moves the source to needs_reconnect, so the panel asks for a reconnect instead of failing.
    def load_playlists
      return unless source && source.active?

      @playlists = source.connector.list_playlists
    rescue Connector::Revoked => e
      source.mark_needs_reconnect!(e.code)
    rescue Connector::Error => e
      @playlists_error = e.code
    end
  end
end
