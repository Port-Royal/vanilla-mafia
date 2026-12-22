module Music
  module Fcm
    # Sends one data message to one device through the FCM HTTP v1 API and answers how it went:
    # - :sent
    # - :retry: rate limit, 5xx or network failure; the caller may try again later
    # - :failed: no use trying again. A token FCM no longer knows is dropped from the device; a refusal of the server's
    #   own credentials is logged as an error.
    # message: { "data" => { String => String }, "android" => { ... } }, as in the payloads of the spec.
    class Sender
      SEND_URL = "https://fcm.googleapis.com/v1/projects/%s/messages:send".freeze
      RETRY_STATUSES = [ 429 ].freeze
      TOKEN_FIELD = "message.token".freeze

      def self.call(device, message) = new(device, message).call

      def initialize(device, message)
        @device = device
        @message = message
      end

      def call
        account = Fcm.service_account
        return :failed unless account && @device.fcm_token

        response = post(account)
        return sent if response.is_a?(Net::HTTPSuccess)
        return :retry if RETRY_STATUSES.include?(response.code.to_i) || response.is_a?(Net::HTTPServerError)

        refused(response)
      rescue Connector::Transient
        :retry
      rescue CredentialsError => e
        log("music.fcm.credentials_refused", detail: e.message)
        :failed
      end

      private

      def post(account)
        uri = URI(format(SEND_URL, account.project_id))
        body = { message: { token: @device.fcm_token, data: @message.fetch("data"), android: @message.fetch("android") } }
        Http.post_json(uri, body, headers: { "Authorization" => "Bearer #{AccessToken.fetch(account)}" })
      end

      def sent
        @device.update!(last_pushed_at: Time.current)
        :sent
      end

      def refused(response)
        error = parse_error(response)
        if token_refused?(error)
          @device.drop_push!
        else
          AccessToken.reset! if response.is_a?(Net::HTTPUnauthorized)
          log("music.fcm.refused", status: response.code.to_i, detail: error["message"])
        end
        :failed
      end

      # UNREGISTERED: the app was uninstalled or the token expired. INVALID_ARGUMENT counts only when it is about the
      # token: FCM says so in a field violation or in the message, and any other invalid argument is the server's bug.
      def token_refused?(error)
        details = Array(error["details"])
        return true if details.any? { it["errorCode"] == "UNREGISTERED" }
        return false unless error["status"] == "INVALID_ARGUMENT"

        details.any? { |detail| Array(detail["fieldViolations"]).any? { it["field"] == TOKEN_FIELD } } ||
          error["message"].to_s.include?("registration token")
      end

      def parse_error(response)
        JSON.parse(response.body).fetch("error", {})
      rescue JSON::ParserError
        {}
      end

      def log(event, **details)
        Rails.logger.error({ event:, device_id: @device.id, **details }.to_json)
      end
    end
  end
end
