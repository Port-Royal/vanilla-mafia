module Music
  # Takes the app's request to remove a track from the playlist, idempotent by its client_id: a client_id the user
  # already sent answers the stored removal before any other check, so a retry never removes twice and never fails
  # because the first one worked. A new request for a track still in the playlist is left to RemoveTrackJob; one for a
  # track already gone ends at once.
  class RequestRemovalService
    CLIENT_ID_MAX_LENGTH = 64

    Result = Data.define(:removal, :created)

    # errors: { field => [Rails error types] }
    class Invalid < StandardError
      attr_reader :errors

      def initialize(errors)
        super("Invalid removal")
        @errors = errors
      end
    end

    class UnknownTrack < StandardError
      attr_reader :key

      def initialize(key)
        super("Not a track of a followed playlist")
        @key = key
      end
    end

    class NotSupported < StandardError
      attr_reader :service

      def initialize(service)
        super("The service cannot remove tracks")
        @service = service
      end
    end

    def self.call(**) = new(**).call

    def initialize(user:, api_token:, client_id:, key:, requested_at:)
      @user = user
      @api_token = api_token
      @client_id = client_id
      @key = key
      @requested_at = requested_at
    end

    def call
      stored = stored_removal
      return Result.new(removal: stored, created: false) if stored

      validate!
      track = MusicTrack.followed_by(@user).find_by(key: @key)
      raise UnknownTrack, @key unless track
      raise NotSupported, track.service unless Connector.classes.fetch(track.service).capabilities.remove

      Result.new(removal: create(track), created: true)
    rescue ActiveRecord::RecordNotUnique
      # The same client_id sent twice at once: the other request inserted it first.
      Result.new(removal: stored_removal, created: false)
    end

    private

    def stored_removal
      @user.music_removals.find_by(client_id: @client_id) if @client_id.is_a?(String)
    end

    def validate!
      errors = { client_id: client_id_error, key: key_error }.compact.transform_values { [ it ] }
      raise Invalid, errors if errors.any?
    end

    def client_id_error
      return "blank" if @client_id.blank?
      return "invalid" unless @client_id.is_a?(String)

      "too_long" if @client_id.length > CLIENT_ID_MAX_LENGTH
    end

    def key_error
      return "blank" if @key.blank?

      "invalid" unless @key.is_a?(String) && MusicTrack::KEY_FORMAT.match?(@key)
    end

    def create(track)
      # requested_at is information only: what does not read as a time is dropped.
      requested_at = @requested_at if @requested_at.is_a?(String)
      attributes = { user: @user, api_token: @api_token, music_track: track, client_id: @client_id, requested_at: }
      return MusicRemoval.create!(**attributes, status: :done, outcome: "already_gone", completed_at: Time.current) if track.state_gone?

      MusicRemoval.create!(**attributes, next_attempt_at: Time.current).tap { RemoveTrackJob.perform_later(it) }
    end
  end
end
