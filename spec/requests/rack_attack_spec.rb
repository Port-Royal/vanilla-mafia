require "rails_helper"

RSpec.describe "Rack::Attack throttling", type: :request do
  before(:all) do
    @middleware_was_installed = Rails.application.middleware.include?(Rack::Attack)
    Rails.application.config.middleware.use(Rack::Attack) unless @middleware_was_installed

    @original_store = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

    @original_throttles = Rack::Attack.throttles.dup
    Rack::Attack.throttles.clear
    RackAttackConfig.install_throttles!

    @original_throttled_responder = Rack::Attack.throttled_responder
    RackAttackConfig.install_throttled_responder!
  end

  after(:all) do
    Rack::Attack.throttled_responder = @original_throttled_responder
    Rack::Attack.cache.store = @original_store
    Rack::Attack.throttles.clear
    @original_throttles.each { |name, throttle| Rack::Attack.throttles[name] = throttle }
    Rails.application.config.middleware.delete(Rack::Attack) unless @middleware_was_installed
  end

  # Throttles count in windows aligned to the epoch. Ten seconds into a minute, a five-minute window and an hour, every
  # request of an example counts in the same window of each throttle, whatever the clock says when the suite runs.
  before { travel_to(Time.utc(2026, 12, 22, 12, 0, 10)) }

  before { Rack::Attack.cache.store.clear }

  def ip_header(ip)
    { "REMOTE_ADDR" => ip }
  end

  describe "login throttle (5/min per IP)" do
    it "allows 5 login attempts then blocks the 6th" do
      5.times do
        post user_session_path, params: { user: { email: "x@example.com", password: "nope" } }, headers: ip_header("1.2.3.4")
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post user_session_path, params: { user: { email: "x@example.com", password: "nope" } }, headers: ip_header("1.2.3.4")
      expect(response).to have_http_status(:too_many_requests)
    end

    it "isolates counters by IP" do
      5.times do
        post user_session_path, params: { user: { email: "x@example.com", password: "nope" } }, headers: ip_header("1.2.3.4")
      end

      post user_session_path, params: { user: { email: "x@example.com", password: "nope" } }, headers: ip_header("5.6.7.8")
      expect(response).not_to have_http_status(:too_many_requests)
    end
  end

  describe "password reset throttle (3/hour per email)" do
    it "blocks the 4th request for the same email across IPs" do
      3.times do |i|
        post user_password_path, params: { user: { email: "alice@example.com" } }, headers: ip_header("9.9.9.#{i}")
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post user_password_path, params: { user: { email: "alice@example.com" } }, headers: ip_header("9.9.9.99")
      expect(response).to have_http_status(:too_many_requests)
    end

    it "normalizes email casing and whitespace" do
      3.times do
        post user_password_path, params: { user: { email: "Alice@example.com" } }, headers: ip_header("9.9.9.1")
      end

      post user_password_path, params: { user: { email: "  alice@EXAMPLE.com  " } }, headers: ip_header("9.9.9.2")
      expect(response).to have_http_status(:too_many_requests)
    end

    it "tracks different emails separately" do
      3.times do
        post user_password_path, params: { user: { email: "alice@example.com" } }, headers: ip_header("9.9.9.1")
      end

      post user_password_path, params: { user: { email: "bob@example.com" } }, headers: ip_header("9.9.9.1")
      expect(response).not_to have_http_status(:too_many_requests)
    end
  end

  describe "password reset per-IP throttle (10/hour)" do
    it "blocks the 11th request from the same IP even when emails rotate" do
      10.times do |i|
        post user_password_path, params: { user: { email: "user#{i}@example.com" } }, headers: ip_header("7.7.7.7")
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post user_password_path, params: { user: { email: "user11@example.com" } }, headers: ip_header("7.7.7.7")
      expect(response).to have_http_status(:too_many_requests)
    end
  end

  describe "registration throttle (5/hour per IP)" do
    it "blocks the 6th registration attempt from the same IP" do
      5.times do |i|
        post user_registration_path, params: { user: { email: "new#{i}@example.com", password: "secret123", password_confirmation: "secret123" } }, headers: ip_header("3.3.3.3")
        expect(response).not_to have_http_status(:too_many_requests)
      end

      post user_registration_path, params: { user: { email: "new6@example.com", password: "secret123", password_confirmation: "secret123" } }, headers: ip_header("3.3.3.3")
      expect(response).to have_http_status(:too_many_requests)
    end
  end

  describe "CSP violation report throttle (#{RackAttackConfig::CSP_REPORTS_LIMIT}/min per IP)" do
    def post_report(ip)
      post csp_violation_reports_path,
           params: { "csp-report" => {} }.to_json,
           headers: ip_header(ip).merge("CONTENT_TYPE" => "application/csp-report")
    end

    it { expect(RackAttackConfig::CSP_REPORTS_LIMIT).to eq(20) }

    context "when an IP has sent the limit" do
      before { RackAttackConfig::CSP_REPORTS_LIMIT.times { post_report("8.8.8.8") } }

      it "still accepted the last allowed report" do
        expect(response).to have_http_status(:no_content)
      end

      it "blocks the next report from that IP" do
        post_report("8.8.8.8")

        expect(response).to have_http_status(:too_many_requests)
      end

      it "does not block another IP" do
        post_report("8.8.4.4")

        expect(response).to have_http_status(:no_content)
      end

      it "does not block other requests from that IP" do
        get root_path, headers: ip_header("8.8.8.8")

        expect(response).not_to have_http_status(:too_many_requests)
      end

      it "does not block posts to other paths from that IP" do
        post user_session_path, params: { user: { email: "x@example.com", password: "nope" } }, headers: ip_header("8.8.8.8")

        expect(response).not_to have_http_status(:too_many_requests)
      end
    end

    context "when the counter window has passed" do
      before { RackAttackConfig::CSP_REPORTS_LIMIT.times { post_report("8.8.8.8") } }

      it "accepts reports again" do
        travel_to(61.seconds.from_now) { post_report("8.8.8.8") }

        expect(response).to have_http_status(:no_content)
      end
    end

    context "when the same IP sends GET requests to the report path" do
      before { RackAttackConfig::CSP_REPORTS_LIMIT.times { get csp_violation_reports_path, headers: ip_header("8.8.8.8") } }

      it "does not count them against the report limit" do
        post_report("8.8.8.8")

        expect(response).to have_http_status(:no_content)
      end
    end
  end

  describe "global per-IP throttle (500 / 5 min)" do
    it "eventually blocks on sustained traffic from a single IP" do
      Rack::Attack.throttles.delete("req/ip")
      Rack::Attack.throttle("req/ip", limit: 3, period: 5.minutes) { |req| RackAttackConfig.client_ip(req) }

      3.times { get root_path, headers: ip_header("4.4.4.4") }
      get root_path, headers: ip_header("4.4.4.4")

      expect(response).to have_http_status(:too_many_requests)
    ensure
      Rack::Attack.throttles.delete("req/ip")
      Rack::Attack.throttle("req/ip", limit: 500, period: 5.minutes) { |req| RackAttackConfig.client_ip(req) }
    end
  end

  describe "broadcast state polls (#{RackAttackConfig::BROADCAST_STATE_LIMIT} / 5 min)" do
    before { RackAttackConfig.install_throttles!(global_limit: 2, broadcast_state_limit: 3) }
    after { RackAttackConfig.install_throttles! }

    def poll(table = 1)
      get broadcast_state_path(table), headers: ip_header("6.6.6.6")
    end

    context "when the polls reach their own limit" do
      before do
        3.times { poll }
        get root_path, headers: ip_header("6.6.6.6")
      end

      it "does not count them against the global limit" do
        expect(response).not_to have_http_status(:too_many_requests)
      end
    end

    context "when the polls pass their own limit" do
      before do
        3.times { |table| poll(table + 1) }
        poll
      end

      it { expect(response).to have_http_status(:too_many_requests) }
    end

    context "when the other pages of the address pass the global limit" do
      before do
        3.times { get "/broadcast/tables/1/soon", headers: ip_header("6.6.6.6") }
      end

      it { expect(response).to have_http_status(:too_many_requests) }

      # Rack::Attack answers the request itself, below the middleware that adds the header.
      it { expect(response.headers["permissions-policy"]).to eq(PermissionsPolicyHeader::HEADER_VALUE) }
    end

    context "when posts to the state address pass the global limit" do
      before do
        3.times { post "/broadcast/tables/1/state.json", headers: ip_header("6.6.6.6") }
      end

      it { expect(response).to have_http_status(:too_many_requests) }
    end

    it { expect(RackAttackConfig::BROADCAST_STATE_LIMIT).to eq(3000) }
  end

  describe "throttled answers" do
    before { RackAttackConfig.install_throttles!(global_limit: 2) }
    after { RackAttackConfig.install_throttles! }

    context "when API requests pass the global limit" do
      before { 3.times { get api_v1_me_path, headers: ip_header("2.2.2.2") } }

      it { expect(response).to have_http_status(:too_many_requests) }

      it "answers the API error envelope" do
        expect(response.parsed_body).to eq(
          "error" => { "code" => "too_many_requests", "message" => "Too many requests", "details" => {} }
        )
      end

      it { expect(response.media_type).to eq("application/json") }

      it "says when the window ends" do
        expect(response.headers["retry-after"]).to eq("290")
      end

      it { expect(response.headers["cache-control"]).to eq("private, no-store") }
    end

    context "when other requests pass the global limit" do
      before { 3.times { get root_path, headers: ip_header("2.2.2.3") } }

      it { expect(response).to have_http_status(:too_many_requests) }

      it { expect(response.body).to eq("Retry later\n") }

      it { expect(response.media_type).to eq("text/plain") }

      it { expect(response.headers).not_to have_key("retry-after") }
    end

    context "when a path only starts like the API" do
      before { 3.times { get "/apiary", headers: ip_header("2.2.2.4") } }

      it { expect(response.body).to eq("Retry later\n") }
    end
  end
end
