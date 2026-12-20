class CspViolationReportsController < ActionController::API
  CSP_REPORT_TYPE = "application/csp-report"
  REPORTS_API_TYPE = "application/reports+json"
  ACCEPTED_TYPES = [ CSP_REPORT_TYPE, REPORTS_API_TYPE ].freeze

  # A browser report is a few kilobytes; anything far larger is not one, so it is dropped unread.
  MAX_BODY_BYTES = 64.kilobytes

  # The directives Rails' ContentSecurityPolicy builder knows (its own list is private). The directive becomes the
  # Sentry title, and Sentry groups by title: taking any string a client sends would let it open unlimited issues.
  KNOWN_DIRECTIVES = %w[
    base-uri child-src connect-src default-src font-src form-action frame-ancestors frame-src img-src manifest-src
    media-src object-src prefetch-src require-trusted-types-for script-src script-src-attr script-src-elem style-src
    style-src-attr style-src-elem trusted-types worker-src
  ].freeze

  # Only the fields browsers send reach Sentry as extra, so a client cannot attach arbitrary data to an event.
  CSP_REPORT_KEYS = %w[
    blocked-uri column-number disposition document-uri effective-directive line-number original-policy referrer
    script-sample source-file status-code violated-directive
  ].freeze
  REPORTS_API_KEYS = %w[
    blockedURL columnNumber disposition documentURL effectiveDirective lineNumber originalPolicy referrer sample
    sourceFile statusCode
  ].freeze

  # Violations injected by browser extensions (script-src eval, injected scripts) are noise,
  # not caused by our site. Skip them so Sentry only sees violations we can act on.
  EXTENSION_SCHEMES = %w[chrome-extension moz-extension safari-extension safari-web-extension edge-extension webkit-masked-url].freeze

  def create
    return head(:unsupported_media_type) unless ACCEPTED_TYPES.include?(request.media_type)

    parse_and_forward if acceptable_body?
    head :no_content
  end

  private

  # A declared length over the cap is refused before the body is read. raw_post never reads past the declared length,
  # and for a chunked upload Rails' content_length is the size of the body that arrived, so this one check bounds both.
  # JSON.parse accepts invalid UTF-8 inside strings, which would raise later in String methods, so such a body is
  # dropped here too.
  def acceptable_body?
    return false if request.content_length > MAX_BODY_BYTES

    request.raw_post.dup.force_encoding(Encoding::UTF_8).valid_encoding?
  end

  def parse_and_forward
    payload = JSON.parse(request.raw_post)

    # Valid JSON of the wrong shape (an array, a number, null, a string where an object belongs) is as
    # malformed as unparseable input, so it is dropped the same way: every level is type-checked before use.
    case request.media_type
    when CSP_REPORT_TYPE
      forward_single(payload["csp-report"]) if payload.is_a?(Hash)
    when REPORTS_API_TYPE
      payload.each { |entry| forward_reports_api(entry) } if payload.is_a?(Array)
    end
  rescue JSON::ParserError, Encoding::InvalidByteSequenceError, Encoding::UndefinedConversionError
    # Public endpoint — browsers occasionally send malformed or badly-encoded payloads; never 5xx on arbitrary input.
    nil
  end

  def forward_single(report)
    return unless report.is_a?(Hash) && report.present?
    return if browser_extension_noise?(report["source-file"], report["blocked-uri"])

    directive = known_directive(report["effective-directive"], report["violated-directive"])
    Sentry.capture_message("CSP violation: #{directive}", level: :warning, extra: report.slice(*CSP_REPORT_KEYS))
  end

  def forward_reports_api(entry)
    return unless entry.is_a?(Hash) && entry["type"] == "csp-violation"

    body = entry["body"]
    return unless body.is_a?(Hash)
    return if browser_extension_noise?(body["sourceFile"], body["blockedURL"])

    directive = known_directive(body["effectiveDirective"], body["violatedDirective"])
    Sentry.capture_message("CSP violation: #{directive}", level: :warning, extra: body.slice(*REPORTS_API_KEYS))
  end

  def known_directive(*candidates)
    candidates.find { |value| KNOWN_DIRECTIVES.include?(value) } || "unknown"
  end

  def browser_extension_noise?(*fields)
    fields.any? do |value|
      scheme = value.to_s.split("://").first
      EXTENSION_SCHEMES.include?(scheme)
    end
  end
end
