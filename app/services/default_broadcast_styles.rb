# The club's own scenes, shipped with the site so the broadcast works before an admin uploads anything: the three
# variants of the club's local scene folder, kept under db/data/broadcast_styles. The classic style is the default one
# and holds the files every style loads (logo, Telegram code, snow, art); the others hold only their own pages. A style
# whose slug is already taken is left alone, as is a default style an admin has picked; the style on air and the club
# details are set only on a site whose settings were never saved. Running this again never undoes an admin's work.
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

  # All or nothing: a style saved without its files would answer every scene with an error, and the next run would skip
  # it as already there. Inside a migration this joins the migration's transaction, which the error rolls back whole.
  def call
    ActiveRecord::Base.transaction do
      STYLES.each { |style| create_style(**style) }
      create_settings
    end
  end

  private

  def create_style(slug:, name:, position:, fallback:)
    return if BroadcastStyle.exists?(slug:)

    BroadcastStyle.create!(slug:, name:, position:, fallback: fallback && !BroadcastStyle.exists?(fallback: true), files: blobs(slug))
  end

  # Uploaded here, before the style is saved: files attached as IO are written only once the transaction commits, after
  # the rows (and a migration's version) are already in, where a failed write can no longer take them back.
  def blobs(slug)
    ROOT.join(slug).children.map do |path|
      ActiveStorage::Blob.create_and_upload!(io: StringIO.new(path.binread), filename: path.basename.to_s)
    end
  end

  def create_settings
    return if BroadcastSetting.exists?

    BroadcastSetting.create!(active_style: BroadcastStyle.find_by(slug: ON_AIR), **CLUB)
  end
end
