# What the broadcast scenes of one table show: the files of a style, with the fallback style filling the gaps, and the
# data the scenes print. The table's current game gives its judge and competition; with no game on, the competition
# comes from the settings. The club's details, the start time and the style are shared by every table.
class BroadcastTable
  DATE_FORMAT = "%d.%m.%Y".freeze
  # The data-club and data-info keys a page can mark elements with; the help page lists them.
  CLUB_KEYS = %w[name city telegram season].freeze
  INFO_KEYS = %w[table game judge stage season kind date start].freeze
  SCRIPTS = { "club.js" => :club_script, "cover_data.js" => :cover_script }.freeze
  # File names the scenes load these settings' images by, as in the club's local folder.
  IMAGES = { "logo.png" => :logo, "telegram.png" => :telegram_qr }.freeze

  attr_reader :number, :settings, :style

  def initialize(number, settings: BroadcastSetting.current, style: settings.style)
    @number = number
    @settings = settings
    @style = style
  end

  def scene(name)
    file("#{name}#{BroadcastStyle::SCENE_EXTENSION}")
  end

  def file(name)
    settings_image(name) || styles.lazy.filter_map { |candidate| candidate.file(name) }.first
  end

  def scene_names
    styles.flat_map(&:scene_names).uniq.sort
  end

  # The generated script served under +name+ instead of an uploaded file, nil for any other name.
  def script(name)
    method = SCRIPTS[name]
    send(method) if method
  end

  def club
    {
      "name" => settings.club_name.to_s, "city" => settings.city.to_s,
      "telegram" => settings.telegram.to_s, "season" => settings.season_line.to_s
    }
  end

  def info
    @info ||= {
      "table" => number.to_s, "game" => game ? game.game_number.to_s : "", "judge" => game ? game.judge.to_s : "",
      "stage" => competition ? competition.name : "", "season" => competition ? competition.root.name : "",
      "kind" => competition ? I18n.t("activerecord.attributes.competition.kinds.#{competition.kind}") : "",
      "date" => (game && game.played_on || Date.current).strftime(DATE_FORMAT), "start" => settings.start_time.to_s
    }
  end

  # What the local make_cover script wrote to cover_data.js, from the same data. The subtitle names the season only
  # when the stage is part of one.
  def cover
    season = info["season"] == info["stage"] ? "" : info["season"]
    { "type" => info["stage"], "title" => info["date"], "time" => info["start"], "judge" => info["judge"], "subtitle" => season }
  end

  # Changes whenever anything the scenes show does, so an open scene knows to reload. The records go in whole: their
  # update times change with every edit and every uploaded file.
  def version
    Digest::SHA256.hexdigest([ info, settings, *styles ].to_json)
  end

  private

  def styles
    @styles ||= [ style, BroadcastStyle.fallback_style ].compact.uniq
  end

  def settings_image(name)
    return unless IMAGES.key?(name)

    image = settings.public_send(IMAGES.fetch(name))
    image if image.attached?
  end

  def game
    return @game if defined?(@game)

    @game = Game.current_at_table(number)
  end

  def competition
    game ? game.competition : settings.competition
  end

  def club_script
    <<~JS
      // Written by the site from the broadcast settings and the game at table #{number}.
      const CLUB = #{json(club)};
      window.INFO = #{json(info)};
      for (const el of document.querySelectorAll("[data-club]")) el.textContent = CLUB[el.dataset.club] || "";
      for (const el of document.querySelectorAll("[data-info]")) el.textContent = window.INFO[el.dataset.info] || "";
    JS
  end

  def cover_script
    "window.COVER = #{json(cover)};\n"
  end

  def json(data)
    ERB::Util.json_escape(data.to_json)
  end
end
