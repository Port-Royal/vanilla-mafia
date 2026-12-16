# A look of the broadcast scenes, uploaded as the files of the club's local scene folder: every <scene>.html page is a
# scene OBS opens by its name, and the scripts, styles, images and fonts the pages load sit beside them. A file the
# active style lacks comes from the fallback style.
class BroadcastStyle < ApplicationRecord
  include Sluggable
  slug_source :name

  SLUG_FORMAT = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/
  # Flat lowercase names made of dot-separated parts: no folders, no hidden files, always an extension.
  FILE_NAME_FORMAT = /\A[a-z0-9][a-z0-9_-]*(?:\.[a-z0-9_-]+)+\z/
  SCENE_NAME_FORMAT = /\A[a-z0-9][a-z0-9_-]*\z/
  SCENE_EXTENSION = ".html"
  # The type every extension is served as first, then the other types an upload of it may be detected as.
  CONTENT_TYPES = {
    "html" => %w[text/html],
    "js" => %w[text/javascript application/javascript application/x-javascript],
    "css" => %w[text/css],
    "json" => %w[application/json],
    "svg" => %w[image/svg+xml],
    "png" => %w[image/png],
    "jpg" => %w[image/jpeg],
    "jpeg" => %w[image/jpeg],
    "webp" => %w[image/webp],
    "gif" => %w[image/gif],
    "woff" => %w[font/woff],
    "woff2" => %w[font/woff2],
    "ttf" => %w[font/ttf],
    "otf" => %w[font/otf],
    "mp3" => %w[audio/mpeg],
    "mp4" => %w[video/mp4],
    "webm" => %w[video/webm]
  }.freeze
  MAX_FILE_SIZE = 10.megabytes

  has_many_attached :files

  normalizes :slug, with: ->(slug) { slug.strip.downcase }

  validates :name, presence: true
  validates :slug, format: { with: SLUG_FORMAT }
  validate :files_are_usable

  before_save :release_other_fallback, if: :fallback?

  scope :ordered, -> { order(position: :asc, id: :asc) }

  def self.fallback_style
    find_by(fallback: true)
  end

  def self.content_type_for(name)
    CONTENT_TYPES.fetch(extension(name)).first
  end

  def self.extension(name)
    name.rpartition(".").last
  end

  # A file uploaded under the name of one the style already has replaces it, so an edited scene is uploaded again as
  # it is instead of being deleted first.
  def files=(attachables)
    super(Array.wrap(attachables).index_by { |attachable| attachable_name(attachable) }.values)
  end

  # Looked up by name in the one query, with its blob, as every public scene and file asks for one.
  def file(name)
    files_attachments.eager_load(:blob).find_by(active_storage_blobs: { filename: name })
  end

  # The pages that open as scenes: any other file keeps a dot in its name once the page extension is cut off.
  def scene_names
    files_attachments.includes(:blob).map { |file| file.filename.to_s.delete_suffix(SCENE_EXTENSION) }.grep(SCENE_NAME_FORMAT).sort
  end

  private

  def attachable_name(attachable)
    case attachable
    when ActiveStorage::Blob then attachable.filename.to_s
    when Hash then attachable[:filename].to_s
    when String then ActiveStorage::Blob.find_signed!(attachable).filename.to_s
    else attachable.original_filename
    end
  end

  def files_are_usable
    files.each { |file| validate_file(file) }
    files.map { |file| file.filename.to_s }.tally.each { |name, count| errors.add(:files, :duplicate, name:) if count > 1 }
  end

  def validate_file(file)
    name = file.filename.to_s
    return errors.add(:files, :file_name, name:) unless name.match?(FILE_NAME_FORMAT)

    types = CONTENT_TYPES[self.class.extension(name)]
    return errors.add(:files, :file_type, name:) unless types
    return errors.add(:files, :content_type, name:) unless types.include?(file.content_type)

    errors.add(:files, :file_size, name:, count: MAX_FILE_SIZE / 1.megabyte) if file.byte_size > MAX_FILE_SIZE
  end

  def release_other_fallback
    self.class.where.not(id:).update_all(fallback: false)
  end
end
