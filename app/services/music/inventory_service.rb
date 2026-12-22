module Music
  # Replaces the library inventory of a device (one API token) with the keys it reports, and answers which present
  # tracks of the user's followed playlists the library still lacks: what the host has to download. The whole set is
  # checked before anything is stored, so a refused report keeps the previous one.
  class InventoryService
    MAX_KEYS = 20_000

    Result = Data.define(:reported, :missing)

    class TooLarge < StandardError; end

    class Invalid < StandardError
      attr_reader :index, :key

      def initialize(index, key)
        super("Invalid key at #{index}")
        @index = index
        @key = key
      end
    end

    def self.call(api_token, keys) = new(api_token, keys).call

    def initialize(api_token, keys)
      @api_token = api_token
      @keys = keys
    end

    def call
      raise TooLarge, "More than #{MAX_KEYS} keys" if @keys.size > MAX_KEYS

      validate!
      keys = @keys.uniq
      MusicDevice.transaction { store(keys) }
      Result.new(reported: keys.size, missing: missing(keys.to_set))
    end

    private

    def validate!
      index = @keys.index { !(it.is_a?(String) && MusicTrack::KEY_FORMAT.match?(it)) }
      raise Invalid.new(index, @keys[index]) if index
    end

    def store(keys)
      device = MusicDevice.create_or_find_by!(api_token: @api_token)
      device.music_library_entries.delete_all
      MusicLibraryEntry.insert_all!(keys.map { { music_device_id: device.id, key: it } })
      device.update!(inventory_reported_at: Time.current)
    end

    def missing(keys)
      MusicTrack.followed_by(@api_token.user).state_present.in_stored_order.reject { keys.include?(it.key) }
    end
  end
end
