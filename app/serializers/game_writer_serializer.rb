# The writer of a game (GameWriter) as clients see it. `for_api` is the contract's writer object, with `you` for the
# requesting token. `for_judges` is what the web live protocol gets, on the page and over LiveProtocolChannel: a page
# knows itself by its web id and its signed-in user, which the server cannot know when it renders the page, so both go
# along instead.
# Contract: "One writer per game" in docs/superpowers/specs/2026-12-02-mafhost-api-design.md
class GameWriterSerializer
  def initialize(writer)
    @writer = writer
  end

  def for_api(viewer)
    return unless writer

    with_release(identity.merge(you: writer.held_by?(viewer)))
  end

  def for_judges
    return unless writer

    with_release(identity).merge(writer.kind == "web" ? { web_id: writer.web_id, user_id: writer.user_id } : {})
  end

  private

  attr_reader :writer

  def identity
    device = writer.api_token ? { device: writer.api_token.name } : {}
    { kind: writer.kind, **device, user: writer.user_name, claimed_at: time(writer.claimed_at) }
  end

  def with_release(json)
    writer.leads? ? json : json.merge(released_at: time(writer.released_at))
  end

  def time(value)
    value.utc.iso8601(3)
  end
end
