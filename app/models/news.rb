class News < ApplicationRecord
  include Sluggable
  slug_source :title

  SLUG_TITLE_LIMIT = 80

  # Optional only for articles whose author has since deleted their account (#1403): the presence check below still covers new and re-assigned authors.
  belongs_to :author, class_name: "User", optional: true
  belongs_to :competition, optional: true
  belongs_to :game, optional: true

  has_many :taggings, as: :taggable, dependent: :destroy
  has_many :tags, through: :taggings

  has_many :player_mentions, class_name: "NewsPlayerMention", dependent: :destroy
  has_many :mentioned_players, through: :player_mentions, source: :player

  has_many_attached :photos
  has_rich_text :content

  enum :status, { draft: "draft", published: "published" }

  MAX_CONTENT_LENGTH = 50_000
  PHOTO_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_PHOTO_SIZE = 10.megabytes
  MAX_PHOTOS = 20

  # A record left without an author by a deleted account stays editable; setting or clearing the author still checks it.
  validates :author, presence: true, if: -> { new_record? || will_save_change_to_author_id? }
  validates :title, presence: true
  validates :status, presence: true
  validate :content_length_within_limit
  validate :validate_photos, if: -> { photos.attached? }

  scope :visible, -> { published.where(published_at: ..Time.current) }
  scope :recent, -> { order(Arel.sql("published_at IS NULL, published_at DESC, id DESC")) }
  scope :drafts_first, -> { order(Arel.sql("published_at IS NOT NULL, published_at DESC, id DESC")) }
  scope :for_game, ->(game) { where(game:) }
  scope :for_competition, ->(competition) { where(competition: competition) }
  scope :by_author, ->(user) { where(author: user) }
  # Telegram import keys ("chat_id:message_id") live in a JSON array column.
  # json_each unnests it so a key matches a whole element, never a substring
  # ("-100:7" must not match "-100:70").
  scope :with_telegram_message_key, ->(key) {
    where("EXISTS (SELECT 1 FROM json_each(#{quoted_table_name}.telegram_message_keys) WHERE json_each.value = ?)", key)
  }
  scope :mentioning_player, ->(player) {
    via_game = visible.joins(game: :game_participations).where(game_participations: { player_id: player.id })
    via_mention = visible.joins(:player_mentions).where(news_player_mentions: { player_id: player.id })
    visible.where(id: via_game).or(visible.where(id: via_mention)).distinct.recent
  }

  # The player the byline links to: nil when the author has no claimed player or has deleted their account.
  def author_player
    author.player if author
  end

  def visible?
    published? && published_at.present? && published_at <= Time.current
  end

  def publish!
    attrs = { status: :published }
    attrs[:published_at] = Time.current if published_at.blank?
    update!(attrs)
  end

  def unpublish!
    update!(status: :draft)
  end

  def truncated_content(max_length)
    return content if content.blank?

    plain_text = content.body.to_plain_text
    return content if plain_text.length <= max_length

    truncated_plain = truncate_to_paragraph(plain_text, max_length)
    html = truncated_plain.split(/\n+/).map { |line| "<p>#{ERB::Util.html_escape(line)}</p>" }.join
    ActionText::Content.new(html)
  end

  def truncated?(max_length)
    return false if content.blank?

    content.body.to_plain_text.length > max_length
  end

  private

  TRUNCATION_OMISSION = "…"
  private_constant :TRUNCATION_OMISSION

  def truncate_to_paragraph(plain_text, max_length)
    paragraphs = plain_text.split(/\n+/)
    selected = take_fitting(paragraphs, budget_for(max_length), separator: "\n\n")
    return selected.join("\n\n") + TRUNCATION_OMISSION if selected.any?

    truncate_to_sentence(paragraphs.first, max_length)
  end

  def truncate_to_sentence(paragraph, max_length)
    sentences = paragraph.split(/(?<=[.!?…])\s+/)
    selected = take_fitting(sentences, budget_for(max_length), separator: " ")
    return selected.join(" ") + TRUNCATION_OMISSION if selected.any?

    paragraph.truncate(max_length, separator: /\s/, omission: TRUNCATION_OMISSION)
  end

  def budget_for(max_length)
    [ max_length - TRUNCATION_OMISSION.length, 0 ].max
  end

  def take_fitting(parts, max_length, separator:)
    selected = []
    total = 0
    parts.each_with_index do |part, index|
      addition = index.zero? ? part.length : separator.length + part.length
      break if total + addition > max_length
      selected << part
      total += addition
    end
    selected
  end

  def slug_base
    "#{slug_date.strftime('%Y-%m-%d')}-#{slug_title_part}"
  end

  def slug_date
    published_at || created_at || Time.current
  end

  def slug_title_part
    transliterated = CyrillicTransliterator.call(title.to_s).parameterize
    truncated = transliterated.truncate(SLUG_TITLE_LIMIT, separator: "-", omission: "").delete_suffix("-")
    truncated.presence || SecureRandom.hex(Sluggable::TAIL_BYTES)
  end

  def content_length_within_limit
    return if content.blank?

    plain_text_length = content.body.to_plain_text.length
    if plain_text_length > MAX_CONTENT_LENGTH
      errors.add(:content, :too_long, count: MAX_CONTENT_LENGTH)
    end
  end

  def validate_photos
    if photos.count > MAX_PHOTOS
      errors.add(:photos, :too_many, count: MAX_PHOTOS)
    end

    photos.each do |photo|
      unless photo.content_type.in?(PHOTO_CONTENT_TYPES)
        errors.add(:photos, :content_type)
        break
      end

      if photo.byte_size > MAX_PHOTO_SIZE
        errors.add(:photos, :file_size, count: MAX_PHOTO_SIZE / 1.megabyte)
        break
      end
    end
  end
end
