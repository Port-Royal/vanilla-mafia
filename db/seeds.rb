# Roles dictionary
roles = {
  "peace" => "Мирный",
  "mafia" => "Мафия",
  "don" => "Дон",
  "sheriff" => "Шериф"
}

roles.each do |code, name|
  role = Role.find_or_initialize_by(code: code)
  role.name = name
  role.save!
end

# Grants (user permission grants)
Grant::CODES.each do |code|
  Grant.find_or_create_by!(code: code)
end

# Feature toggles
toggle = FeatureToggle.find_or_initialize_by(key: "require_approval")
if toggle.new_record?
  toggle.enabled = true
  toggle.description = "Require admin approval for player claims"
end
toggle.save!

[
  { key: "home_running_tournaments", description: "Show running tournaments on main page" },
  { key: "home_recently_finished", description: "Show recently finished tournaments on main page" },
  { key: "home_recent_games", description: "Show recent games on main page" },
  { key: "home_latest_news", description: "Show latest news on main page" },
  { key: "toast_whats_new", description: "Show What's New toast notification" },
  { key: "news_classic_pagination", description: "Use classic pagination on news page" },
  { key: "news_infinite_scroll", description: "Use infinite scroll on news page" },
  { key: "news_per_page", description: "Number of news articles per page", enabled: false },
  { key: "news_score_keywords", description: "Comma-separated keywords for news scoring (e.g. игра,сезон,турнир)", enabled: true, value: "игра,сезон,турнир,рейтинг,мафия" },
  { key: "news_score_threshold", description: "Minimum news score to create a draft from Telegram message", enabled: true, value: "10" },
  { key: "news_autolink_players", description: "Auto-link player nicknames in news drafts from Telegram" },
  { key: "telegram_thread_window", description: "Combine consecutive Telegram messages from the same author into one news draft", enabled: false },
  { key: "telegram_thread_window_seconds", description: "Window size in seconds for the Telegram message thread", enabled: false, value: "900" },
  { key: "telegram_thread_window_strategy", description: "Window strategy: 'sliding' (resets on each new message) or 'fixed' (from first message)", enabled: false, value: "sliding" },
  { key: "telegram_force_import_enabled", description: "Allow operators to force-import a specific Telegram message into a news draft via DM to the bot", enabled: false },
  { key: "telegram_force_import_max_range", description: "Maximum number of consecutive Telegram messages allowed in one force-import (the +N suffix)", enabled: false, value: "50" },
  { key: "game_breakdown", description: "Enable the internal game breakdown tool for judges and admins", enabled: false },
  { key: "live_protocol", description: "Live judge protocol: keyboard console that records game events during play", enabled: false },
  { key: "music_sync", description: "Music playlist sync for MafHost: connect YouTube in the profile and follow a playlist", enabled: false }
].each do |attrs|
  block_toggle = FeatureToggle.find_or_initialize_by(key: attrs[:key])
  if block_toggle.new_record?
    block_toggle.enabled = attrs.fetch(:enabled, true)
    block_toggle.description = attrs[:description]
    block_toggle.value = attrs[:value] if attrs.key?(:value)
  end
  block_toggle.save!
end

# Validate all feature toggles are seeded
missing_keys = FeatureToggle::KEYS - FeatureToggle.pluck(:key)
raise "Missing feature toggle seeds: #{missing_keys.join(', ')}" if missing_keys.any?

# Club documents: unpublished drafts with titles only; admins write the text and publish them in Avo.
[
  { slug: "league-rules", title: "Регламент лиги", position: 1 },
  { slug: "game-rules", title: "Правила игры", position: 2 },
  { slug: "rating-system", title: "Система рейтинга", position: 3 }
].each do |attrs|
  Document.find_or_create_by!(slug: attrs[:slug]) do |document|
    document.title = attrs[:title]
    document.position = attrs[:position]
  end
end

# The club's broadcast scenes: the three styles of the club's local scene folder, the winter one on air.
DefaultBroadcastStyles.call

# Sample announcements
[
  { version: "1.0.0", grant_code: nil, message_ru: "Добро пожаловать на обновлённый сайт Vanilla Mafia!", message_en: "Welcome to the updated Vanilla Mafia website!" },
  { version: "1.0.0", grant_code: nil, message_ru: "Теперь доступен Зал славы и архив игр.", message_en: "Hall of Fame and game archive are now available." },
  { version: "1.1.0", grant_code: "judge", message_ru: "Судьи: добавлены протоколы игр с автосохранением.", message_en: "Judges: game protocols with autosave added." },
  { version: "1.1.0", grant_code: "editor", message_ru: "Редакторы: добавлено управление новостями.", message_en: "Editors: news management added." },
  { version: "1.2.0", grant_code: nil, message_ru: "Добавлена лента новостей клуба.", message_en: "Club news feed added." },
  { version: "0.29.0", grant_code: "subscriber", message_ru: "Подписчики: добавлен подкаст с RSS-лентой, личным токеном и автоматическим определением длительности эпизодов.", message_en: "Subscribers: podcast added with RSS feed, personal token, and automatic episode duration detection." },
  { version: "0.29.0", grant_code: "judge", message_ru: "Судьи: в боковом меню добавлена ссылка на раздел справки.", message_en: "Judges: help section link added to the sidebar." },
  { version: "0.29.0", grant_code: "admin", message_ru: "Администраторы: в боковом меню добавлена ссылка на раздел справки.", message_en: "Admins: help section link added to the sidebar." },
  { version: "0.29.0", grant_code: nil, message_ru: "Улучшена валидация контента новостей.", message_en: "Improved news content validation." }
].each do |attrs|
  Announcement.find_or_create_by!(attrs)
end

# Admin user (set ADMIN_EMAIL and ADMIN_PASSWORD env vars)
if ENV["ADMIN_EMAIL"].present? && ENV["ADMIN_PASSWORD"].present?
  user = User.find_or_initialize_by(email: ENV["ADMIN_EMAIL"])
  user.password = ENV["ADMIN_PASSWORD"] if user.new_record?
  user.save!

  admin_grant = Grant.find_or_create_by!(code: "admin")
  UserGrant.find_or_create_by!(user: user, grant: admin_grant)
end
