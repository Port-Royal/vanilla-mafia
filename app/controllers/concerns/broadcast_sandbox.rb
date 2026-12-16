# Uploaded style pages and files run on the site's own domain, so they are served in a sandbox. Without
# allow-same-origin a page gets an opaque origin: its scripts cannot read the site's cookies or call it as the signed-in
# admin who previews it. Inside the sandbox the page's own inline scripts and styles run as they do from the local
# folder, everything else loads only from the site, and only the site's own pages may frame it.
module BroadcastSandbox
  extend ActiveSupport::Concern

  POLICY = [
    "sandbox allow-scripts",
    "default-src 'self'",
    "script-src 'self' 'unsafe-inline'",
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob:",
    "font-src 'self' data:",
    "media-src 'self' data: blob:",
    "connect-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'none'",
    "frame-ancestors 'self'"
  ].join("; ").freeze

  included do
    # The site's policy carries a nonce, which would switch 'unsafe-inline' off, so these responses get only this one.
    content_security_policy false
    after_action :apply_sandbox
  end

  private

  # Rails' default headers already add X-Content-Type-Options: nosniff, so no file is read as another type.
  def apply_sandbox
    response.headers["Content-Security-Policy"] = POLICY
  end

  def table_number
    params.fetch(:number, Game::DEFAULT_TABLE).to_i
  end
end
