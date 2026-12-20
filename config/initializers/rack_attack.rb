# frozen_string_literal: true

module RackAttackConfig
  GLOBAL_LIMIT = 500
  # OBS keeps every broadcast scene open, and each asks for its table's state every five seconds: sixty asks a scene in
  # five minutes, so a few tables' scenes would use up the global limit of the streaming machine.
  BROADCAST_STATE_LIMIT = 3000
  BROADCAST_STATE_PATH = %r{\A/broadcast/tables/\d+/state\.json\z}
  # Browsers send one report per violation, so a page that trips the policy sends a burst; twenty a minute covers that
  # and stops one client from filling Sentry.
  CSP_REPORTS_LIMIT = 20
  CSP_REPORTS_PATH = "/csp_violation_reports"

  module_function

  def client_ip(req)
    ActionDispatch::Request.new(req.env).remote_ip
  end

  def broadcast_state?(req)
    req.get? && req.path.match?(BROADCAST_STATE_PATH)
  end

  def install_throttles!(global_limit: GLOBAL_LIMIT, broadcast_state_limit: BROADCAST_STATE_LIMIT)
    Rack::Attack.throttle("req/ip", limit: global_limit, period: 5.minutes) do |req|
      client_ip(req) unless broadcast_state?(req)
    end

    Rack::Attack.throttle("broadcast_state/ip", limit: broadcast_state_limit, period: 5.minutes) do |req|
      client_ip(req) if broadcast_state?(req)
    end

    Rack::Attack.throttle("logins/ip", limit: 5, period: 1.minute) do |req|
      client_ip(req) if req.path == "/users/sign_in" && req.post?
    end

    Rack::Attack.throttle("csp_reports/ip", limit: CSP_REPORTS_LIMIT, period: 1.minute) do |req|
      client_ip(req) if req.path == CSP_REPORTS_PATH && req.post?
    end

    Rack::Attack.throttle("password_resets/email", limit: 3, period: 1.hour) do |req|
      next unless req.path == "/users/password" && req.post?

      email = req.params.dig("user", "email").to_s.downcase.strip
      email.presence
    end

    Rack::Attack.throttle("password_resets/ip", limit: 10, period: 1.hour) do |req|
      client_ip(req) if req.path == "/users/password" && req.post?
    end

    Rack::Attack.throttle("registrations/ip", limit: 5, period: 1.hour) do |req|
      client_ip(req) if req.path == "/users" && req.post?
    end
  end

  def subscribe_to_notifications!
    ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |_name, _start, _finish, _id, payload|
      req = payload[:request]
      Rails.logger.warn(
        "[rack-attack] throttled #{req.env["rack.attack.matched"]} " \
        "ip=#{client_ip(req)} path=#{req.path} method=#{req.request_method}"
      )
    end
  end
end

return unless Rails.env.production?

Rails.application.config.middleware.use Rack::Attack
Rack::Attack.cache.store = Rails.cache
RackAttackConfig.install_throttles!
RackAttackConfig.subscribe_to_notifications!
