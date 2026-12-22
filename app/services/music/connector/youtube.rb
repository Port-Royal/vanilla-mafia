require "json"

module Music
  module Connector
    # YouTube (Music) through the YouTube Data API v3. Reading and removing playlist items come with gh-1440.
    class Youtube < Base
      API = "https://www.googleapis.com/youtube/v3".freeze
      PAGE_SIZE = 50
      QUOTA_ZONE = "America/Los_Angeles".freeze
      DEFAULT_RETRY_AFTER = 60
      RATE_LIMIT_REASONS = %w[rateLimitExceeded userRateLimitExceeded].freeze

      def self.service = "youtube"
      def self.capabilities = Capabilities.new(remove: true, isrc: false, duration: true)
      def self.oauth = GoogleOauth.new
      # Read-only is not enough to delete playlist items.
      def self.scope = "https://www.googleapis.com/auth/youtube"

      # The daily quota resets at midnight Pacific time.
      def self.quota_reset_after(time)
        time.in_time_zone(QUOTA_ZONE).tomorrow.beginning_of_day
      end

      def list_playlists
        pages("playlists", part: "snippet,contentDetails", mine: "true").map do |item|
          PlaylistRef.new(external_id: item["id"], title: item.dig("snippet", "title"),
                          item_count: item.dig("contentDetails", "itemCount"))
        end
      end

      def account
        channel = get("channels", part: "snippet", mine: "true").fetch("items", []).first
        raise Error.new("the account has no YouTube channel", code: "no_channel") unless channel

        Account.new(account_id: channel["id"], account_name: channel.dig("snippet", "title"))
      end

      private

      # Every item of every page, or an error: a page token seen twice is an incomplete read.
      def pages(resource, **params)
        items = []
        seen = Set.new
        page_token = nil
        loop do
          page = get(resource, **params, maxResults: PAGE_SIZE, pageToken: page_token)
          items.concat(page.fetch("items", []))
          page_token = page["nextPageToken"]
          break if page_token.blank?
          raise Transient.new("page token #{page_token} seen twice", code: "incomplete_read") unless seen.add?(page_token)
        end
        items
      end

      def get(resource, **params)
        uri = URI("#{API}/#{resource}")
        uri.query = URI.encode_www_form(params.compact)
        authorized do |access_token|
          parse(Http.get(uri, headers: { "Authorization" => "Bearer #{access_token}" }))
        end
      end

      def parse(response)
        raise Unauthorized if response.is_a?(Net::HTTPUnauthorized)
        raise error_for(response) unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body)
      rescue JSON::ParserError
        raise Transient.new("unreadable YouTube response", code: "invalid_response")
      end

      def error_for(response)
        return Transient.new("HTTP #{response.code}") if response.is_a?(Net::HTTPServerError)

        reason = error_reason(response)
        if reason == "quotaExceeded"
          QuotaExceeded.new(reason, retry_at: self.class.quota_reset_after(Time.current))
        elsif response.is_a?(Net::HTTPTooManyRequests) || RATE_LIMIT_REASONS.include?(reason)
          RateLimited.new(reason, retry_after: retry_after(response))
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
