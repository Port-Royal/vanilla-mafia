require "json"

module Music
  module Connector
    # YouTube (Music) through the YouTube Data API v3. Quota: 1 unit per page read, 50 per deleted playlist item.
    class Youtube < Base
      API = "https://www.googleapis.com/youtube/v3".freeze
      PAGE_SIZE = 50
      QUOTA_ZONE = "America/Los_Angeles".freeze
      DEFAULT_RETRY_AFTER = 60
      RATE_LIMIT_REASONS = %w[rateLimitExceeded userRateLimitExceeded].freeze
      READ_ERRORS = { "playlistNotFound" => PlaylistNotFound, "playlistItemsNotAccessible" => PlaylistNotFound }.freeze
      DELETE_ERRORS = { "playlistItemsNotAccessible" => Forbidden, "forbidden" => Forbidden }.freeze
      # YouTube Music's auto-generated artist channels.
      TOPIC_SUFFIX = " - Topic".freeze
      ARTIST_TITLE = /\A(.+?) - (.+)\z/

      def self.service = "youtube"
      def self.capabilities = Capabilities.new(remove: true, isrc: false, duration: true)
      def self.oauth = GoogleOauth.new
      # Read-only is not enough to delete playlist items.
      def self.scope = "https://www.googleapis.com/auth/youtube"
      def self.track_url(external_id) = "https://music.youtube.com/watch?v=#{external_id}"
      def self.playlist_url(external_id) = "https://music.youtube.com/playlist?list=#{external_id}"

      # The daily quota resets at midnight Pacific time.
      def self.quota_reset_after(time)
        time.in_time_zone(QUOTA_ZONE).tomorrow.beginning_of_day
      end

      def list_playlists
        items_of(pages("playlists", part: "snippet,contentDetails", mine: "true")).map do |item|
          PlaylistRef.new(external_id: item["id"], title: item.dig("snippet", "title"),
                          item_count: item.dig("contentDetails", "itemCount"))
        end
      end

      def read_playlist(external_id, known_durations: Set.new)
        title = playlist_title(external_id)
        entries = playlist_entries(external_id)
        durations = durations_of(entries.map { video_id(_1) }.uniq.reject { known_durations.include?(_1) })
        items = entries.group_by { video_id(_1) }.map { |video_id, group| item_from(video_id, group, durations) }
        Snapshot.new(external_id:, title:, items:, read_at: Time.current)
      end

      def account
        channel = get("channels", part: "snippet", mine: "true").fetch("items", []).first
        raise Error.new("the account has no YouTube channel", code: "no_channel") unless channel

        Account.new(account_id: channel["id"], account_name: channel.dig("snippet", "title"))
      end

      private

      # Each playlist item id is deleted on its own; one already gone is skipped.
      def remove_track(_playlist_external_id, track)
        removed = track.item_ids.select { delete_item(_1) }
        RemoveResult.new(outcome: removed.empty? ? :already_gone : :removed, removed_item_ids: removed)
      end

      # playlists.list answers an unknown id with no items rather than a 404.
      def playlist_title(external_id)
        playlist = get("playlists", part: "snippet", id: external_id).fetch("items", []).first
        raise PlaylistNotFound, "playlist #{external_id} not found" unless playlist

        playlist.dig("snippet", "title")
      end

      # totalResults also counts entries the API does not list, so a mismatch is only logged.
      def playlist_entries(external_id)
        pages = pages("playlistItems", part: "snippet,contentDetails,status", playlistId: external_id)
        entries = items_of(pages)
        total = pages.first.dig("pageInfo", "totalResults")
        if total && total != entries.size
          Rails.logger.warn("YouTube playlist #{external_id}: read #{entries.size} items, totalResults #{total}")
        end
        entries
      end

      def durations_of(video_ids)
        video_ids.each_slice(PAGE_SIZE).flat_map { |ids| get("videos", part: "contentDetails", id: ids.join(",")).fetch("items", []) }
                 .to_h { [ _1["id"], duration_ms(_1.dig("contentDetails", "duration")) ] }
      end

      def duration_ms(iso8601)
        ActiveSupport::Duration.parse(iso8601.to_s).in_milliseconds.to_i
      rescue ActiveSupport::Duration::ISO8601Parser::ParsingError
        nil
      end

      def item_from(video_id, entries, durations)
        snippet = entries.first["snippet"]
        artist, title = artist_and_title(snippet["videoOwnerChannelTitle"], snippet["title"])
        Item.new(key: "#{self.class.service}:#{video_id}", external_id: video_id, item_ids: entries.pluck("id"), artist:, title:,
                 duration_ms: durations[video_id], isrc: nil, playable: playable?(entries.first))
      end

      # A Topic channel names the artist; any other channel is the uploader, so "Artist - Title" is split instead.
      def artist_and_title(channel, title)
        return [ channel.delete_suffix(TOPIC_SUFFIX), title ] if channel.to_s.end_with?(TOPIC_SUFFIX)

        split = ARTIST_TITLE.match(title)
        split ? split.captures : [ channel, title ]
      end

      # A deleted video keeps its playlist item but loses its owner.
      def playable?(entry)
        entry.dig("status", "privacyStatus") != "private" && entry.dig("snippet", "videoOwnerChannelTitle").present?
      end

      def video_id(entry) = entry.dig("contentDetails", "videoId")

      # Every page, or an error: a page token seen twice, or a later page that fails, is an incomplete read.
      def pages(resource, **params)
        pages = []
        seen = Set.new
        page_token = nil
        loop do
          pages << page(resource, params, page_token)
          page_token = pages.last["nextPageToken"]
          break if page_token.blank?
          raise Transient.new("page token #{page_token} seen twice", code: "incomplete_read") unless seen.add?(page_token)
        end
        pages
      end

      # Quota, rate limit and token errors keep their class: callers wait on them differently.
      def page(resource, params, page_token)
        get(resource, **params, maxResults: PAGE_SIZE, pageToken: page_token)
      rescue Transient => e
        raise if page_token.nil?

        raise Transient.new(e.message, code: "incomplete_read")
      end

      def items_of(pages) = pages.flat_map { _1.fetch("items", []) }

      def get(resource, **params)
        response = request(:get, resource, params)
        raise error_for(response, READ_ERRORS) unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body)
      rescue JSON::ParserError
        raise Transient.new("unreadable YouTube response", code: "invalid_response")
      end

      # true when deleted, false when the item was gone already
      def delete_item(item_id)
        response = request(:delete, "playlistItems", { id: item_id })
        return true if response.is_a?(Net::HTTPSuccess)
        return false if error_reason(response) == "playlistItemNotFound"

        raise error_for(response, DELETE_ERRORS)
      end

      def request(verb, resource, params)
        uri = URI("#{API}/#{resource}")
        uri.query = URI.encode_www_form(params.compact)
        authorized do |access_token|
          response = Http.public_send(verb, uri, headers: { "Authorization" => "Bearer #{access_token}" })
          raise Unauthorized if response.is_a?(Net::HTTPUnauthorized)

          response
        end
      end

      # reason_errors: the error class per reason, for the reasons whose meaning depends on the call.
      def error_for(response, reason_errors)
        return Transient.new("HTTP #{response.code}") if response.is_a?(Net::HTTPServerError)

        reason = error_reason(response)
        if reason == "quotaExceeded"
          QuotaExceeded.new(reason, retry_at: self.class.quota_reset_after(Time.current))
        elsif response.is_a?(Net::HTTPTooManyRequests) || RATE_LIMIT_REASONS.include?(reason)
          RateLimited.new(reason, retry_after: retry_after(response))
        elsif reason_errors.key?(reason)
          reason_errors.fetch(reason).new("HTTP #{response.code} #{reason}")
        else
          Error.new("HTTP #{response.code} #{reason}", code: reason ? reason.underscore : "http_#{response.code}")
        end
      end

      # Retry-After may also be an HTTP date; anything but whole seconds waits the default.
      def retry_after(response)
        Integer(response["Retry-After"], exception: false) || DEFAULT_RETRY_AFTER
      end

      def error_reason(response)
        JSON.parse(response.body).dig("error", "errors", 0, "reason")
      rescue JSON::ParserError
        nil
      end
    end
  end
end
