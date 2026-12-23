require "rails_helper"

RSpec.describe RackAttackConfig do
  let(:middleware) { instance_double(Rails::Configuration::MiddlewareStackProxy, use: nil) }
  let(:listeners_before) { ActiveSupport::Notifications.notifier.listeners_for("throttle.rack_attack") }

  def rack_attack_request(path, env = {})
    Rack::Attack::Request.new(Rack::MockRequest.env_for(path, { method: "POST", "REMOTE_ADDR" => "1.2.3.4" }.merge(env)))
  end

  def discriminator(name, request)
    Rack::Attack.throttles[name].block.call(request)
  end

  around do |example|
    store = Rack::Attack.cache.store
    throttles = Rack::Attack.throttles.dup
    responder = Rack::Attack.throttled_responder
    example.run
  ensure
    Rack::Attack.cache.store = store
    Rack::Attack.throttles.replace(throttles)
    Rack::Attack.throttled_responder = responder
  end

  it { expect(described_class::GLOBAL_LIMIT).to eq(500) }

  describe ".install!" do
    before do
      listeners_before
      Rack::Attack.throttles.clear
      Rack::Attack.cache.store = ActiveSupport::Cache::NullStore.new
      described_class.install!(middleware)
    end

    after do
      new_listeners = ActiveSupport::Notifications.notifier.listeners_for("throttle.rack_attack") - listeners_before
      new_listeners.each { |listener| ActiveSupport::Notifications.unsubscribe(listener) }
    end

    it { expect(middleware).to have_received(:use).with(Rack::Attack) }

    it { expect(Rack::Attack.cache.store).to be(Rails.cache) }

    it "installs every throttle with its limit and period" do
      expect(Rack::Attack.throttles.transform_values { |throttle| [ throttle.limit, throttle.period ] }).to eq(
        "req/ip" => [ described_class::GLOBAL_LIMIT, 300 ],
        "broadcast_state/ip" => [ described_class::BROADCAST_STATE_LIMIT, 300 ],
        "logins/ip" => [ 5, 60 ],
        "csp_reports/ip" => [ described_class::CSP_REPORTS_LIMIT, 60 ],
        "password_resets/email" => [ 3, 3600 ],
        "password_resets/ip" => [ 10, 3600 ],
        "registrations/ip" => [ 5, 3600 ]
      )
    end

    {
      "logins/ip" => "/users/sign_in",
      "csp_reports/ip" => "/csp_violation_reports",
      "password_resets/ip" => "/users/password",
      "registrations/ip" => "/users"
    }.each do |name, path|
      context "with the #{name} throttle" do
        it { expect(discriminator(name, rack_attack_request(path))).to eq("1.2.3.4") }

        it { expect(discriminator(name, rack_attack_request(path, method: "GET"))).to be_nil }

        it { expect(discriminator(name, rack_attack_request("#{path}/other"))).to be_nil }
      end
    end

    context "with the password_resets/email throttle" do
      def reset_request(params, method: "POST")
        rack_attack_request("/users/password", method: method, params: params)
      end

      it "normalizes the email" do
        expect(discriminator("password_resets/email", reset_request({ user: { email: " Alice@Example.COM " } })))
          .to eq("alice@example.com")
      end

      it { expect(discriminator("password_resets/email", reset_request({ user: { email: "" } }))).to be_nil }

      it { expect(discriminator("password_resets/email", reset_request({}))).to be_nil }

      it { expect(discriminator("password_resets/email", reset_request({ user: { email: "a@b.c" } }, method: "GET"))).to be_nil }
    end

    context "when an API request is throttled" do
      let(:request) do
        rack_attack_request("/api/v1/me", "rack.attack.match_data" => { period: 300, epoch_time: 310 })
      end

      it "answers with the API responder" do
        expect(Rack::Attack.throttled_responder.call(request)).to eq(described_class.throttled_response(request))
      end

      it { expect(Rack::Attack.throttled_responder.call(request).first).to eq(429) }

      it { expect(Rack::Attack.throttled_responder.call(request).second).to include("retry-after" => "290") }
    end

    context "when a request is throttled" do
      let(:request) { rack_attack_request("/users/sign_in", "rack.attack.matched" => "logins/ip") }

      before do
        allow(Rails.logger).to receive(:warn)
        ActiveSupport::Notifications.instrument("throttle.rack_attack", request: request)
      end

      it "logs the throttle" do
        expect(Rails.logger).to have_received(:warn)
          .with("[rack-attack] throttled logins/ip ip=1.2.3.4 path=/users/sign_in method=POST").once
      end
    end

    context "when another event is instrumented" do
      before do
        allow(Rails.logger).to receive(:warn)
        ActiveSupport::Notifications.instrument("blocklist.rack_attack", request: rack_attack_request("/users"))
      end

      it { expect(Rails.logger).not_to have_received(:warn) }
    end
  end

  describe ".throttled_response" do
    context "when a non-API request is throttled with the retry-after header on" do
      let(:request) { rack_attack_request("/", "rack.attack.match_data" => { period: 300, epoch_time: 310 }) }

      around do |example|
        retry_after_header = Rack::Attack.configuration.throttled_response_retry_after_header
        Rack::Attack.configuration.throttled_response_retry_after_header = true
        example.run
      ensure
        Rack::Attack.configuration.throttled_response_retry_after_header = retry_after_header
      end

      it "passes the request to rack-attack's responder" do
        expect(described_class.throttled_response(request).second).to include("retry-after" => "290")
      end
    end
  end
end
