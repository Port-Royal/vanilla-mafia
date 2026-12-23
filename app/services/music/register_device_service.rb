module Music
  # Registers the FCM token of a device (one API token), replacing the one it had: FCM rotates tokens. The same token
  # sent by another API token moves to this one, so a push never reaches a device twice. The row exists from the first
  # PUT device or PUT inventory, whichever comes first.
  class RegisterDeviceService
    FCM_TOKEN_MAX_LENGTH = 4096
    APP_VERSION_MAX_LENGTH = 32

    # errors: { field => [Rails error types] }
    class Invalid < StandardError
      attr_reader :errors

      def initialize(errors)
        super("Invalid device")
        @errors = errors
      end
    end

    def self.call(...) = new(...).call

    def initialize(api_token, fcm_token:, app_version:)
      @api_token = api_token
      @fcm_token = fcm_token
      @app_version = app_version
    end

    def call
      validate!
      now = Time.current
      MusicDevice.transaction do
        MusicDevice.where(fcm_token: @fcm_token).where.not(api_token_id: @api_token.id)
                   .update_all(fcm_token: nil, fcm_token_registered_at: nil, updated_at: now)
        MusicDevice.create_or_find_by!(api_token: @api_token).tap do |device|
          device.update!(fcm_token: @fcm_token, fcm_token_registered_at: now, app_version: @app_version)
        end
      end
    end

    private

    def validate!
      errors = { fcm_token: fcm_token_error, app_version: app_version_error }.compact.transform_values { [ it ] }
      raise Invalid, errors if errors.any?
    end

    def fcm_token_error
      return "blank" if @fcm_token.blank?
      return "invalid" unless @fcm_token.is_a?(String)

      "too_long" if @fcm_token.length > FCM_TOKEN_MAX_LENGTH
    end

    def app_version_error
      return if @app_version.nil?
      return "invalid" unless @app_version.is_a?(String)

      "too_long" if @app_version.length > APP_VERSION_MAX_LENGTH
    end
  end
end
