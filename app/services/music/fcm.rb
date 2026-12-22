require "json"
require "openssl"

module Music
  # Firebase Cloud Messaging for MafHost pushes. The service account comes from credentials `music.fcm`; without it
  # pushes are off and every notification goes to Telegram.
  module Fcm
    ServiceAccount = Data.define(:project_id, :client_email, :private_key)

    # Google refused the service account, or FCM refused the server's credentials: no retry helps.
    class CredentialsError < StandardError; end

    # The JSON key is kept as is (a string); written as YAML it arrives as a hash.
    def self.service_account
      config = Rails.application.config.x.music
      return if config.fcm_project_id.blank? || config.fcm_service_account.blank?

      key = config.fcm_service_account
      key = JSON.parse(key) if key.is_a?(String)
      key = key.stringify_keys
      ServiceAccount.new(project_id: config.fcm_project_id, client_email: key.fetch("client_email"),
                         private_key: OpenSSL::PKey::RSA.new(key.fetch("private_key")))
    end
  end
end
