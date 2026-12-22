module Music
  # The only code that talks to a music service. Everything else works on the value objects below; each service is
  # one subclass of Base, listed in `classes`.
  module Connector
    Capabilities = Data.define(:remove, :isrc, :duration)
    PlaylistRef = Data.define(:external_id, :title, :item_count)
    Item = Data.define(:key, :external_id, :item_ids, :artist, :title, :duration_ms, :isrc, :playable)
    # items: complete, in playlist order, one per key
    Snapshot = Data.define(:external_id, :title, :items, :read_at)
    # outcome: :removed or :already_gone
    RemoveResult = Data.define(:outcome, :removed_item_ids)
    Account = Data.define(:account_id, :account_name)
    Token = Data.define(:access_token, :refresh_token, :expires_at, :scopes)

    # `code` is stable snake_case, stored in last_error / outcome columns.
    class Error < StandardError
      def initialize(message = nil, code: nil)
        super(message)
        @code = code
      end

      def code
        @code || self.class.name.demodulize.underscore
      end
    end

    # Token revoked or refresh refused: the source needs a reconnect.
    class Revoked < Error; end
    # Playlist deleted or no longer readable with this account.
    class PlaylistNotFound < Error; end
    # The account may read but not edit the playlist.
    class Forbidden < Error; end
    # Network error, timeout, 5xx, incomplete read.
    class Transient < Error; end
    # The service cannot do this (see capabilities).
    class Unsupported < Error; end

    # Daily quota used up; retry_at is the next reset.
    class QuotaExceeded < Error
      attr_reader :retry_at

      def initialize(message = nil, retry_at:, code: nil)
        super(message, code:)
        @retry_at = retry_at
      end
    end

    # Short-term limit; retry_after in seconds.
    class RateLimited < Error
      attr_reader :retry_after

      def initialize(message = nil, retry_after:, code: nil)
        super(message, code:)
        @retry_after = retry_after
      end
    end

    def self.classes
      { Youtube.service => Youtube }
    end

    def self.services
      classes.keys
    end

    def self.for(source)
      classes.fetch(source.service).new(source)
    end
  end
end
