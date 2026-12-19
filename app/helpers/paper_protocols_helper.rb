# Writes the paper protocol's values the way a judge fills the blank by hand: a blank cell for what is not recorded.
module PaperProtocolsHelper
  WILL_PARTS = %i[sheriff wheel red black].freeze

  # Extra points as the judge writes them, "0,4"; none is a blank cell rather than a zero.
  def paper_number(value)
    return if value.blank? || value.zero?

    number_with_precision(value, precision: 2, strip_insignificant_zeros: true)
  end

  # The date's day, month and year for the blank's "__/__/____", blanks for a game saved without a date.
  def paper_date_parts(date)
    return [ nil, nil, nil ] if date.nil?

    [ date.strftime("%d"), date.strftime("%m"), date.year ]
  end

  # A revote row: the candidate's seat, how many voted for them, or who did.
  def paper_revote_cell(candidate, field)
    case field
    when :seat then candidate.seat
    when :count then candidate.voters.size
    else candidate.voters.join(" ")
    end
  end

  # A peaceful player's role cell stays blank.
  def paper_role(role_code)
    t("paper_protocols.sheet.roles.#{role_code}", default: "") if role_code
  end

  def paper_shot(cell)
    cell == :miss ? t("paper_protocols.sheet.mark") : cell
  end

  # The seats a vote sent out, an X when it sent nobody, blank when the day ended undecided.
  def paper_left(left)
    return if left.nil?

    left.empty? ? t("paper_protocols.sheet.mark") : left.join(", ")
  end

  # "Ш 2 К 1 6 Ч 3", then the will's own text.
  def paper_will(will)
    return if will.nil?

    parts = will.to_h.slice(*WILL_PARTS).filter_map { |part, seats| will_part(part, Array(seats)) }
    parts << tag.span(will.text, class: "paper-will-text") if will.text.present?
    safe_join(parts, " ")
  end

  private

  def will_part(part, seats)
    tag.span("#{t("paper_protocols.sheet.will_parts.#{part}")} #{seats.join(' ')}", class: "paper-will-part") if seats.any?
  end
end
