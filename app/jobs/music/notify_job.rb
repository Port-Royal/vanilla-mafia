module Music
  # Delivers one notification: an FCM push to each device of the user that can take one (or to the devices named),
  # and a Telegram DM when none of them was reached: no device, no token, or every push failed. A push FCM asks to
  # try later is tried again after 1 and 5 minutes; the DM waits for those tries. Skips users without music access.
  class NotifyJob < ApplicationJob
    RETRY_WAITS = [ 1.minute, 5.minutes ].freeze

    queue_as :default

    # The user was deleted while the job waited.
    discard_on ActiveJob::DeserializationError

    # message: { "data", "android" } for the push (absent for a DM only) and "text" for the DM.
    def perform(user, message, device_ids: nil, attempt: 1, reached: false)
      return unless user.music_sync_access?

      retry_ids = []
      devices(user, message, device_ids).each do |device|
        case push(user, device, message)
        when :sent then reached = true
        when :retry then retry_ids << device.id
        end
      end
      wait = RETRY_WAITS[attempt - 1]
      if retry_ids.any? && wait
        self.class.set(wait:).perform_later(user, message, device_ids: retry_ids, attempt: attempt + 1, reached:)
      elsif !reached
        send_dm(user, message.fetch("text"))
      end
    end

    private

    # A push that breaks counts as not reached: raising would skip the DM, and a re-run would push again to the devices
    # already reached.
    def push(user, device, message)
      Fcm::Sender.call(device, message)
    rescue StandardError => e
      Rails.logger.error({ event: "music.notification.push_failed", user_id: user.id, device_id: device.id, error: "#{e.class}: #{e.message}" }.to_json)
      :failed
    end

    def devices(user, message, device_ids)
      return [] unless message.key?("data")

      scope = MusicDevice.pushable.of_user(user).order(:id)
      device_ids ? scope.where(id: device_ids) : scope
    end

    # The chat id of a private chat with the bot is the Telegram user id. The DM reaches the user only once they have
    # started the bot; BotDmService logs a refusal.
    def send_dm(user, text)
      author = user.telegram_authors.order(:id).first
      return Rails.logger.info({ event: "music.notification.unreachable", user_id: user.id }.to_json) unless author

      Telegram::BotDmService.call(chat_id: author.telegram_user_id, text:)
    end
  end
end
