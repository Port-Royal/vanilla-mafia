class CompetitionVideo < ApplicationRecord
  # Pasted links often carry no-break, zero-width or byte-order-mark characters, which plain strip leaves in place.
  EDGE_BLANKS = /\A[[:space:]\u200B\uFEFF]+|[[:space:]\u200B\uFEFF]+\z/
  # The video is shown as a link on the public page, so only a single web address is accepted.
  URL_FORMAT = /\Ahttps?:\/\/[^[:space:]\u200B\uFEFF]+\z/i

  belongs_to :competition, inverse_of: :videos

  normalizes :url, :title, with: ->(value) { value.gsub(EDGE_BLANKS, "").presence }

  validates :url, presence: true
  validates :url, format: { with: URL_FORMAT }, allow_nil: true

  before_create :place_last, if: -> { position.nil? }

  private

  def place_last
    self.position = self.class.where(competition_id:).maximum(:position).to_i + 1
  end
end
