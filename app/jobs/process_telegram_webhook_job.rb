class ProcessTelegramWebhookJob < ApplicationJob
  queue_as :default

  limits_concurrency to: 1,
                     key: ->(payload) {
                       message = payload["message"] || payload["edited_message"]
                       message&.dig("from", "id")
                     },
                     duration: 5.minutes

  MAX_TITLE_LENGTH = 255
  MIN_TEXT_LENGTH = 500

  THREAD_TOGGLE = "telegram_thread_window".freeze
  THREAD_SECONDS_SETTING = "telegram_thread_window_seconds".freeze
  THREAD_STRATEGY_SETTING = "telegram_thread_window_strategy".freeze
  DEFAULT_THREAD_SECONDS = 900
  DEFAULT_THREAD_STRATEGY = "sliding".freeze

  def perform(payload)
    parsed = Telegram::MessageParser.call(payload)
    return if parsed.nil?

    return if dispatch_force_import?(payload, parsed)

    author = TelegramAuthor.find_by_telegram_user_id(parsed.from_id)
    return if author.nil?

    news_author = author.ensure_user!
    if news_author.nil?
      log_no_linked_user(author, parsed)
      return
    end

    return if redelivered?(payload, parsed)

    open_thread = find_open_thread(news_author)
    if open_thread.present?
      append_to_thread(open_thread, parsed)
      return
    end

    return if parsed.raw_text_length < MIN_TEXT_LENGTH
    return if below_score_threshold?(parsed)

    create_new_draft(news_author, parsed)
  end

  private

  def dispatch_force_import?(payload, parsed)
    message = payload["message"] || payload["edited_message"]
    return false if message.nil?
    return false unless message.dig("chat", "type") == "private"
    # Editing a link DM must not import the range a second time; an edited DM is
    # swallowed here so it never reaches the normal import either.
    return true if payload["message"].nil?

    operator_author = TelegramAuthor.find_by_telegram_user_id(parsed.from_id)
    return false if operator_author.nil?

    operator_user = operator_author.ensure_user!
    return false if operator_user.nil?

    link = Telegram::MessageLinkParser.call(parsed.raw_text)
    if link.nil?
      Telegram::BotDmService.call(
        chat_id: message.dig("chat", "id"),
        text: I18n.t("telegram.force_import.bad_link")
      )
      return true
    end

    Telegram::ForceImportService.call(
      parsed_link: link,
      operator_chat_id: message.dig("chat", "id"),
      operator_user: operator_user
    )
    true
  end

  def thread_window_enabled?
    FeatureToggle.enabled?(THREAD_TOGGLE)
  end

  def thread_window_seconds
    FeatureToggle.value_for(THREAD_SECONDS_SETTING, default: DEFAULT_THREAD_SECONDS).to_i
  end

  def thread_window_strategy
    FeatureToggle.value_for(THREAD_STRATEGY_SETTING, default: DEFAULT_THREAD_STRATEGY)
  end

  def find_open_thread(news_author)
    return nil unless thread_window_enabled?

    cutoff = Time.current - thread_window_seconds
    column = thread_window_strategy == "fixed" ? :telegram_thread_started_at : :telegram_thread_last_message_at

    News.where(author: news_author, status: :draft)
        .where("#{column} > ?", cutoff)
        .order(telegram_thread_last_message_at: :desc)
        .first
  end

  # A single source message can be delivered more than once — Telegram re-sends
  # webhook updates on delivery failures and emits an +edited_message+ on every
  # edit, and the job itself may be retried. Tracking the imported message keys
  # per news keeps the import idempotent: a message that is already in any news
  # (draft, thread or published) never makes a second draft, never re-notifies
  # the editors and is never folded into an article twice. A retry whose first
  # attempt committed the draft but failed to notify the editors notifies them
  # now. The check is best effort against concurrent deliveries:
  # +limits_concurrency+ runs one job per sender at a time, but its semaphore
  # expires after +duration+, so a job stuck longer than that can overlap the
  # next delivery of the same message.
  def redelivered?(payload, parsed)
    news = imported_news(parsed)
    return false if news.nil?

    apply_edit(news, parsed) if payload["message"].nil?
    notify_editors(news) if news.editors_notification_pending?
    true
  end

  # Drafts duplicated before this check existed share a key; the oldest one is
  # the original import. A message without a message_id has a nil key, which
  # matches no news (SQL NULL equals nothing), so it is always imported.
  def imported_news(parsed)
    News.with_telegram_message_key(message_key(parsed)).first
  end

  # An edit replaces the text of the draft it created, so editors review what
  # the author actually means to say. Only a draft built from that one message
  # is rewritten: a thread draft mixes several messages and cannot be spliced,
  # news that has ever been published is the editors' version by then, and a
  # draft whose title or body no longer matches the import digest has been
  # reworked by an editor (or predates the digest) and is left alone. Photos
  # stay as imported, even when the edit swaps the photo: the gallery is not
  # touched and photos embedded in a thread opener follow the edited text.
  def apply_edit(news, parsed)
    return unless editable_by_telegram_edit?(news, parsed)

    News.transaction do
      news.update!(
        title: parsed.text.truncate(MAX_TITLE_LENGTH),
        content: parsed.html_content + embedded_attachments_html(news)
      )
      AutolinkPlayersInNewsService.call(news)
      record_import_digest(news)
    end
  end

  def editable_by_telegram_edit?(news, parsed)
    news.draft? && news.published_at.nil? && news.telegram_message_keys.size == 1 &&
      parsed.text.present? && news.telegram_import_digest == import_digest(news)
  end

  def embedded_attachments_html(news)
    news.content.body.attachments.map(&:to_html).join
  end

  # Taken after the autolink rewrite, so the digest matches the stored draft.
  def record_import_digest(news)
    news.update_column(:telegram_import_digest, import_digest(news))
  end

  def import_digest(news)
    Digest::SHA256.hexdigest([ news.title, news.content.body.to_html ].join("\0"))
  end

  # Telegram message_ids are only unique within a chat, so a draft tracks the
  # composite "chat_id:message_id" to avoid colliding with a different message
  # that happens to share the numeric id in another chat. Returns nil when the
  # update carries no message_id, in which case the message is always appended.
  def message_key(parsed)
    return nil if parsed.message_id.nil?

    "#{parsed.chat_id}:#{parsed.message_id}"
  end

  def append_to_thread(news, parsed)
    parts = [ news.content.body.to_html ]
    photo = download_photo(parsed.photo_file_id)
    parts << embedded_photo_html(photo) if photo
    parts << parsed.html_content if parsed.text.present?

    news.update!(
      content: parts.join,
      telegram_thread_last_message_at: Time.current,
      telegram_message_keys: news.telegram_message_keys + Array(message_key(parsed))
    )

    AutolinkPlayersInNewsService.call(news)
  end

  # The photo is downloaded before the transaction, so a slow Telegram API call
  # never holds the database write lock. Everything that builds the draft then
  # commits or rolls back as one: a failure leaves no half-built draft for the
  # retry to find and skip. Editors hear about the draft only once it is
  # committed; editors_notification_pending lets a retry finish that step.
  def create_new_draft(news_author, parsed)
    photo = download_photo(parsed.photo_file_id)
    news = News.transaction { build_draft(news_author, parsed, photo) }
    notify_editors(news)
  end

  def build_draft(news_author, parsed, photo)
    news = News.new(
      title: parsed.text.truncate(MAX_TITLE_LENGTH),
      content: parsed.html_content,
      author: news_author,
      status: :draft,
      telegram_message_keys: Array(message_key(parsed)),
      editors_notification_pending: true
    )

    if thread_window_enabled?
      now = Time.current
      news.telegram_thread_started_at = now
      news.telegram_thread_last_message_at = now
    end

    news.save!

    if photo
      if thread_window_enabled?
        news.update!(content: news.content.body.to_html + embedded_photo_html(photo))
      else
        attach_photo_to_gallery(news, photo)
      end
    end

    AutolinkPlayersInNewsService.call(news)
    record_import_digest(news)
    news
  end

  def notify_editors(news)
    NotifyEditorsAboutDraftService.call(news)
    news.update!(editors_notification_pending: false)
  end

  # Returns the successful download, or nil when there is no photo or Telegram
  # would not serve it; a failed download imports the message without the photo.
  def download_photo(file_id)
    return nil if file_id.blank?

    result = Telegram::DownloadFileService.call(file_id)
    result if result.success?
  end

  def embedded_photo_html(download)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: download.io,
      filename: download.filename,
      content_type: download.content_type
    )
    ActionText::Attachment.from_attachable(blob).to_html
  end

  def attach_photo_to_gallery(news, download)
    news.photos.attach(
      io: download.io,
      filename: download.filename,
      content_type: download.content_type
    )
  end

  def log_no_linked_user(author, parsed)
    Rails.logger.warn(
      { event: "telegram_webhook.no_linked_user", from_id: parsed.from_id, telegram_author_id: author.id }.to_json
    )
  end

  SCORE_THRESHOLD_SETTING = "news_score_threshold"
  DEFAULT_SCORE_THRESHOLD = 10

  def below_score_threshold?(parsed)
    return false unless FeatureToggle.enabled?(SCORE_THRESHOLD_SETTING)

    threshold = FeatureToggle.value_for(SCORE_THRESHOLD_SETTING, default: DEFAULT_SCORE_THRESHOLD).to_i
    score = Telegram::NewsScorer.call(parsed)
    decision = score < threshold ? :rejected : :accepted
    payload = { event: "telegram_webhook.#{decision}", score: score, threshold: threshold, from_id: parsed.from_id }.to_json
    if decision == :rejected
      Rails.logger.debug(payload)
      true
    else
      Rails.logger.info(payload)
      false
    end
  end
end
