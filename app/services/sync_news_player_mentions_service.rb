# A news item mentions exactly the players its body links to, whether the
# autolinker or an editor wrote the link, so every edit path calls this after
# saving the body. Absolute links are accepted because an editor pastes the
# full profile URL; the slug still has to name an existing player.
class SyncNewsPlayerMentionsService
  PLAYER_HREF = %r{\A(?:https?://[^/]+)?/players/([^/?#]+)/?(?:[?#]|\z)}

  def self.call(news)
    new(news).call
  end

  def initialize(news)
    @news = news
  end

  def call
    player_ids = Player.where(slug: linked_slugs).ids
    NewsPlayerMention.where(news: @news).where.not(player_id: player_ids).delete_all
    record_mentions(player_ids)
  end

  private

  def linked_slugs
    body = @news.content.body
    return [] if body.nil?

    Nokogiri::HTML.fragment(body.to_html).css("a[href]").filter_map { |anchor| anchor["href"][PLAYER_HREF, 1] }
  end

  # One statement for every linked player: insert_all skips the rows the
  # (news_id, player_id) unique index already holds, whether an earlier sync
  # or a concurrent run wrote them.
  def record_mentions(player_ids)
    rows = player_ids.map { |player_id| { news_id: @news.id, player_id: player_id } }
    NewsPlayerMention.insert_all(rows)
  end
end
