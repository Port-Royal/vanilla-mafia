# A scene page as OBS gets it: the uploaded HTML as it is, but for a <base> that points its relative addresses (club.js,
# logo.png, snow.js) at the style's files and a script that reloads the page once the table's state changes.
class BroadcastScenePage
  LIVE_RELOAD = Rails.root.join("app/javascript/broadcast/live_reload.js").read.freeze
  # Where the <base> goes, best first: it must come before any address it resolves.
  BASE_ANCHORS = [ /<head\b[^>]*>/i, /<html\b[^>]*>/i, /<!doctype\b[^>]*>/i ].freeze
  BODY_END = %r{</body\s*>}i

  def initialize(html, base_href:, state_url:, version:)
    @html = html.dup.force_encoding(Encoding::UTF_8).scrub
    @base_href = base_href
    @state_url = state_url
    @version = version
  end

  def to_s
    with_reload(with_base(@html))
  end

  private

  def with_base(html)
    base = %(<base href="#{ERB::Util.html_escape(@base_href)}">)
    anchor = BASE_ANCHORS.find { |pattern| html.match?(pattern) }
    anchor ? html.sub(anchor) { |tag| "#{tag}#{base}" } : "#{base}#{html}"
  end

  def with_reload(html)
    options = ERB::Util.json_escape({ url: @state_url, version: @version }.to_json)
    script = %(<script type="module">\n#{LIVE_RELOAD}\nstartLiveReload(#{options})\n</script>\n)
    body_end = html.rindex(BODY_END)
    body_end ? html.insert(body_end, script) : "#{html}#{script}"
  end
end
