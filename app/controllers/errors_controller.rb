class ErrorsController < ActionController::Base
  # An OBS source keeps the page it opened, so a broadcast scene that is not there yet reloads until it is uploaded.
  BROADCAST_PATH = %r{\A/broadcast/}
  BROADCAST_REFRESH = 30

  layout "application"

  # The exceptions app is called past the middleware that adds the Content-Security-Policy header, and with the request
  # of the action that failed, which may carry that action's policy: a broadcast scene switches the site's one off. An
  # error page is a page of the site, so it takes the site's policy back, as every request starts with it, and sends the
  # header itself, as the middleware would, with the nonce its layout prints. Requested directly, an error page goes
  # through the middleware too, which leaves a header already there alone.
  before_action :restore_site_content_security_policy
  after_action :send_content_security_policy

  def show
    allowed_codes = %w[404 422 500]
    requested_code = request.path_parameters[:code].to_s
    @code = allowed_codes.include?(requested_code) ? requested_code : "500"
    @refresh = BROADCAST_REFRESH if broadcast?

    render status: @code
  end

  private

  def broadcast?
    request.original_fullpath.match?(BROADCAST_PATH)
  end

  def restore_site_content_security_policy
    site = Rails.application.env_config
    request.content_security_policy = framable_by_site(site[ActionDispatch::ContentSecurityPolicy::Request::POLICY])
    request.content_security_policy_report_only = site[ActionDispatch::ContentSecurityPolicy::Request::POLICY_REPORT_ONLY]
  end

  # The admin page previews each scene in a frame, and the site's policy denies every frame: a scene's 404 page lets the
  # site frame it, or it never reloads into the scene there. The site's policy is shared, so the page gets a copy.
  def framable_by_site(policy)
    return policy unless policy && broadcast?

    policy.clone.tap { it.frame_ancestors :self }
  end

  def send_content_security_policy
    policy = request.content_security_policy or return
    response.headers[content_security_policy_header] = policy.build(
      self, request.content_security_policy_nonce, request.content_security_policy_nonce_directives
    )
  end

  def content_security_policy_header
    if request.content_security_policy_report_only
      ActionDispatch::Constants::CONTENT_SECURITY_POLICY_REPORT_ONLY
    else
      ActionDispatch::Constants::CONTENT_SECURITY_POLICY
    end
  end
end
