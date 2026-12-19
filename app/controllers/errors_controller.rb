class ErrorsController < ActionController::Base
  # An OBS source keeps the page it opened, so a broadcast scene that is not there yet reloads until it is uploaded.
  BROADCAST_PATH = %r{\A/broadcast/}
  BROADCAST_REFRESH = 30

  layout "application"

  # The exceptions app is called past the middleware that adds the Content-Security-Policy header, and with the request
  # of the action that failed, which may carry that action's policy: a broadcast scene switches the site's one off. An
  # error page is a page of the site, so it takes the site's policy back and sends the header itself, as the middleware
  # would, with the nonce its layout prints.
  before_action :restore_site_content_security_policy
  after_action :send_content_security_policy

  def show
    allowed_codes = %w[404 422 500]
    requested_code = request.path_parameters[:code].to_s
    @code = allowed_codes.include?(requested_code) ? requested_code : "500"
    @refresh = BROADCAST_REFRESH if request.original_fullpath.match?(BROADCAST_PATH)

    render status: @code
  end

  private

  def restore_site_content_security_policy
    request.content_security_policy = Rails.application.config.content_security_policy
    request.content_security_policy_report_only = Rails.application.config.content_security_policy_report_only
  end

  def send_content_security_policy
    response.headers[content_security_policy_header] = request.content_security_policy.build(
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
