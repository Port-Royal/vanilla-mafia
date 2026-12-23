module Music
  # The notifications of music sync: what each one pushes to MafHost (an FCM data message with counts, never track
  # names, so the app reads the details through the API) and the Telegram text sent when no device is reached. Each
  # call enqueues a Music::NotifyJob; payloads follow the spec's "Notifications" section.
  module Notifications
    CHANGES_TTL = 1.day
    MISSING_TTL = 1.day
    STATE_TTL = 1.week

    module_function

    # After a diff run that recorded changes; counts and cursor are those of the run.
    def changes(playlist, changes)
      added = changes.count(&:kind_added?)
      gone = changes.size - added
      deliver(playlist.music_source.user,
              push({ type: "music_changes", cursor: changes.last.id, added:, gone: }, priority: "high", ttl: CHANGES_TTL)) do
        summary = [ (t("added", count: added) if added.positive?), (t("gone", count: gone) if gone.positive?) ].compact.join(", ")
        t("changes", title: playlist.title, summary:)
      end
    end

    # The present tracks a device's library still lacks: a reminder to that device only.
    def missing(device, count)
      deliver(device.api_token.user, push({ type: "music_missing", count: }, priority: "normal", ttl: MISSING_TTL), device_ids: [ device.id ]) do
        t("missing", tracks: t("tracks", count:))
      end
    end

    # Once per transition of the source to needs_reconnect.
    def needs_reconnect(source)
      deliver(source.user, push({ type: "music_source", service: source.service, state: "needs_reconnect" }, priority: "normal", ttl: STATE_TTL)) do
        t("needs_reconnect", service: t("services.#{source.service}"))
      end
    end

    # Reads have failed for a day.
    def sync_failing(playlist)
      source = playlist.music_source
      deliver(source.user,
              push({ type: "music_sync_failing", service: source.service, error: playlist.last_read_error }, priority: "normal", ttl: STATE_TTL)) do
        t("sync_failing", title: playlist.title)
      end
    end

    # The host has to remove the track by hand. A DM only: the push carries no track names, and the app learns of the
    # failure from the removal's status.
    def removal_failed(removal)
      track = removal.music_track
      deliver(removal.user, {}) { t("removal_failed", track: "#{track.artist} — #{track.title}") }
    end

    # FCM wants every data value as a string; collapse_key keeps only the last push of a type on an offline device.
    def push(data, priority:, ttl:)
      { "data" => data.to_h { |key, value| [ key.to_s, value.to_s ] },
        "android" => { "priority" => priority, "collapse_key" => data.fetch(:type), "ttl" => "#{ttl.to_i}s" } }
    end

    # The DM text, rendered by the block, is in the user's language.
    def deliver(user, push, device_ids: nil, &text)
      NotifyJob.perform_later(user, push.merge("text" => I18n.with_locale(user.locale, &text)), device_ids:)
    end

    def t(key, **)
      I18n.t("music.notifications.#{key}", **)
    end
  end
end
