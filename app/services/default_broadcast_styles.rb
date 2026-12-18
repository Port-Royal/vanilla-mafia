# The club's own scenes, shipped with the site so the broadcast works before an admin uploads anything: the three
# variants of the club's local scene folder, kept under db/data/broadcast_styles. The classic style is the default one
# and holds the files every style loads (logo, Telegram code, snow, art); the others hold only their own pages. A style
# whose slug is already taken is left alone, as is a default style, a style on air or club details an admin has set, so
# running this again never undoes an admin's work.
class DefaultBroadcastStyles
  ROOT = Rails.root.join("db/data/broadcast_styles")
  STYLES = [
    { slug: "classic", name: "Классика", position: 1, fallback: true },
    { slug: "gold", name: "Цвета клуба", position: 2, fallback: false },
    { slug: "winter", name: "Зимний сезон", position: 3, fallback: false }
  ].freeze
  # The season running when the styles were shipped, Season 6 "Зимний".
  ON_AIR = "winter".freeze
  # What the club's local club.js held.
  CLUB = { club_name: "ЧиМафия", city: "Чиангмай", telegram: "@ru_chimafia", season_line: "Сезон 6 · «Зимний»" }.freeze

  def self.call
    new.call
  end

  def call
    STYLES.each { |style| create_style(**style) }
    fill_settings
  end

  private

  def create_style(slug:, name:, position:, fallback:)
    return if BroadcastStyle.exists?(slug:)

    BroadcastStyle.create!(slug:, name:, position:, fallback: fallback && !BroadcastStyle.exists?(fallback: true), files: files(slug))
  end

  def files(slug)
    ROOT.join(slug).children.map { |path| { io: StringIO.new(path.binread), filename: path.basename.to_s } }
  end

  def fill_settings
    settings = BroadcastSetting.instance
    settings.active_style ||= BroadcastStyle.find_by(slug: ON_AIR)
    CLUB.each { |field, value| settings[field] = value if settings[field].blank? }
    settings.save!
  end
end
