require "base64"

module Music
  module Fcm
    # The OAuth access token of the service account, from a JWT signed with its key (RFC 7523), cached in the process
    # for its hour: every push needs one, and Google answers the same token anyway.
    class AccessToken
      TOKEN_URI = URI("https://oauth2.googleapis.com/token").freeze
      SCOPE = "https://www.googleapis.com/auth/firebase.messaging".freeze
      GRANT_TYPE = "urn:ietf:params:oauth:grant-type:jwt-bearer".freeze
      LIFETIME = 1.hour
      REFRESH_MARGIN = 1.minute

      Cached = Data.define(:value, :expires_at)

      @mutex = Mutex.new

      class << self
        def fetch(account)
          @mutex.synchronize do
            @cached = nil if @cached && @cached.expires_at <= REFRESH_MARGIN.from_now
            (@cached ||= request(account)).value
          end
        end

        # After FCM refused the token.
        def reset!
          @mutex.synchronize { @cached = nil }
        end

        private

        def request(account)
          response = Http.post_form(TOKEN_URI, grant_type: GRANT_TYPE, assertion: assertion(account, Time.current))
          raise Connector::Transient.new("HTTP #{response.code}", code: "fcm_auth_unavailable") if response.is_a?(Net::HTTPServerError)
          raise CredentialsError, refusal(response) unless response.is_a?(Net::HTTPSuccess)

          body = JSON.parse(response.body)
          raise CredentialsError, "no access token" if body["access_token"].blank?

          Cached.new(value: body["access_token"], expires_at: Time.current + body["expires_in"].to_i.seconds)
        end

        def assertion(account, now)
          claims = { iss: account.client_email, scope: SCOPE, aud: TOKEN_URI.to_s, iat: now.to_i, exp: (now + LIFETIME).to_i }
          input = [ { alg: "RS256", typ: "JWT" }, claims ].map { encode(it.to_json) }.join(".")
          "#{input}.#{encode(account.private_key.sign(OpenSSL::Digest.new("SHA256"), input))}"
        end

        def encode(bytes)
          Base64.urlsafe_encode64(bytes, padding: false)
        end

        def refusal(response)
          body = JSON.parse(response.body)
          "#{body["error"]}: #{body["error_description"]}"
        rescue JSON::ParserError
          "HTTP #{response.code}"
        end
      end
    end
  end
end
