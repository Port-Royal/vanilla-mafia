module Music
  # Once a day (config/recurring.yml): each device that reported its library and still lacks present tracks of the
  # user's followed playlists gets one reminder with their count. last_reminded_at keeps a retried or doubled run from
  # reminding twice. Devices of revoked API tokens and users without music sync access are skipped.
  class RemindMissingJob < ApplicationJob
    REMIND_INTERVAL = 20.hours

    queue_as :default

    def perform
      return unless FeatureToggle.enabled?(User::MUSIC_SYNC_FEATURE)

      due_devices.each do |device|
        user = device.api_token.user
        next unless user.music_sync_access?

        count = missing_count(device, user)
        next if count.zero?

        device.update!(last_reminded_at: Time.current)
        Notifications.missing(device, count)
      end
    end

    private

    def due_devices
      MusicDevice.active.where.not(inventory_reported_at: nil)
                 .where("music_devices.last_reminded_at IS NULL OR music_devices.last_reminded_at <= ?", REMIND_INTERVAL.ago)
                 .includes(api_token: :user).order(:id)
    end

    def missing_count(device, user)
      MusicTrack.followed_by(user).state_present.where.not(key: device.music_library_entries.select(:key)).count
    end
  end
end
