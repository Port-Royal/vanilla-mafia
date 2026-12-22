# Music playlist sync (gh-1437). The OAuth client of the YouTube connector is optional: without it the connect flow is
# off (404). The Active Record encryption keys guard the stored OAuth tokens, so production refuses to boot without them.
Rails.application.config.x.music = ActiveSupport::OrderedOptions.new
Rails.application.config.x.music.youtube_client_id = Rails.application.credentials.dig(:music, :youtube, :client_id)
Rails.application.config.x.music.youtube_client_secret = Rails.application.credentials.dig(:music, :youtube, :client_secret)
# FCM pushes to MafHost are optional too: without the service account every notification goes to Telegram.
Rails.application.config.x.music.fcm_project_id = Rails.application.credentials.dig(:music, :fcm, :project_id)
Rails.application.config.x.music.fcm_service_account = Rails.application.credentials.dig(:music, :fcm, :service_account)

if Rails.env.production? && !ENV["SECRET_KEY_BASE_DUMMY"]
  missing = %i[primary_key deterministic_key key_derivation_salt].select do |key|
    Rails.application.credentials.dig(:active_record_encryption, key).blank?
  end
  if missing.any?
    raise "Active Record encryption keys are missing: #{missing.join(', ')}. Set credentials.active_record_encryption."
  end
end
