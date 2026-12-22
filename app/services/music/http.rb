require "net/http"

module Music
  # Net::HTTP with the timeouts every connector call uses; a network failure becomes Connector::Transient.
  module Http
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 15
    NETWORK_ERRORS = [ Timeout::Error, SocketError, IOError, SystemCallError, OpenSSL::SSL::SSLError ].freeze

    def self.get(uri, headers: {})
      request(uri, Net::HTTP::Get.new(uri, headers))
    end

    def self.delete(uri, headers: {})
      request(uri, Net::HTTP::Delete.new(uri, headers))
    end

    def self.post_form(uri, form)
      post = Net::HTTP::Post.new(uri)
      post.set_form_data(form)
      request(uri, post)
    end

    def self.post_json(uri, body, headers: {})
      post = Net::HTTP::Post.new(uri, headers.merge("Content-Type" => "application/json"))
      post.body = body.to_json
      request(uri, post)
    end

    def self.request(uri, request)
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: OPEN_TIMEOUT,
                                          read_timeout: READ_TIMEOUT) do |http|
        http.request(request)
      end
    rescue *NETWORK_ERRORS => e
      raise Connector::Transient.new("#{e.class}: #{e.message}", code: "network_error")
    end
  end
end
