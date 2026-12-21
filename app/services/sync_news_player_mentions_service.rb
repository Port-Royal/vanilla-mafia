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
    player_ids.each { |player_id| record_mention(player_id) }
  end

  private

  def linked_slugs
    body = @news.content.body
    return [] if body.nil?

    Nokogiri::HTML.fragment(body.to_html).css("a[href]").filter_map { |anchor| anchor["href"][PLAYER_HREF, 1] }
  end

  def record_mention(player_id)
    NewsPlayerMention.find_or_create_by!(news: @news, player_id: player_id)
  rescue ActiveRecord::RecordInvalid
    # A concurrent run inserted this mention between our find and create. The
    # uniqueness validation proves it exists — nothing to do.
  end
end
