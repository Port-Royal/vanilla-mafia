module GameBreakdownsHelper
  BLACK_ROLES = %w[mafia don].freeze

  def breakdown_result_label(result)
    return t("game_breakdowns.results.unknown") if result.blank?

    t("game_breakdowns.results.#{result}")
  end

  def breakdown_seat_names(breakdown)
    breakdown.seats.to_h { |seat| [ seat.number, seat.name ] }
  end

  def breakdown_seat_label(seat_names, number)
    name = seat_names[number]
    return number.to_s if name.blank?

    "#{number} — #{name}"
  end

  # A new move starts as the speaker's own comment.
  def breakdown_move_defaults(context)
    { kind: "other", actor_seat: context.move_actor_seat }
  end

  # Kinds whose meaning is not obvious from the name get a hint in the move form.
  def breakdown_move_kind_hints
    t("game_breakdowns.move_kind_hints").transform_keys(&:to_s)
  end

  # Labels for fields whose meaning depends on the move kind.
  def breakdown_move_field_labels
    t("game_breakdowns.move_field_labels").deep_stringify_keys
  end

  def breakdown_move_summary(move, seat_names, foul_number: nil)
    foul = t("game_breakdowns.editor.foul_number", number: foul_number) if foul_number
    [ t("game_breakdowns.move_kinds.#{move.kind}"), foul, breakdown_move_details(move, seat_names) ].compact_blank.join(" · ")
  end

  def breakdown_move_details(move, seat_names)
    details = []
    details << breakdown_seat_label(seat_names, move.target_seat) if move.target_seat
    details << t("game_breakdowns.claimed_colors.#{move.claimed_color}") if move.claimed_color
    details << move.best_move_seats.join(", ") if move.best_move_seats
    details << t("game_breakdowns.removal_reasons.#{move.removal_reason}") if move.removal_reason
    details << move.text if move.text.present?
    details.join(" · ")
  end

  # Candidate rounds tally by seat; a lift round tallies its supporters under `for`.
  def breakdown_tally_label(round, key, seat_names)
    return t("game_breakdowns.lift_choices.#{key}") if round.lift?

    breakdown_seat_label(seat_names, key)
  end

  # A voter without a ballot stays on "не голосовал": the judge records a non-voter's vote explicitly (4.4.9).
  def breakdown_vote_value(result, voter)
    vote = breakdown_vote_for(result, voter)
    vote.candidate_seat if vote
  end

  def breakdown_vote_outcome_label(result)
    return t("game_breakdowns.vote_outcomes.awaiting", count: result.missing_voters.size) if result.awaiting_votes?

    t("game_breakdowns.vote_outcomes.#{result.outcome}")
  end

  def breakdown_lift_value(result, voter)
    vote = breakdown_vote_for(result, voter)
    return if vote.nil?

    vote.for_lift.to_s
  end

  # «не голосовал» is the select's blank default, so «За» is the only real choice.
  def breakdown_lift_options
    [ [ t("game_breakdowns.lift_choices.for"), "true" ] ]
  end

  # A lift reads as supporters out of the alive players (everyone who voted for it plus everyone who did not).
  def breakdown_tally_count(result, voters)
    return voters.size.to_s unless result.round.lift?

    t("game_breakdowns.editor.lift_count", count: voters.size, total: voters.size + result.missing_voters.size)
  end

  # Outcome and killed seat are one choice: a kill is only ever valid with a seat, so offering them as two
  # fields would let the editor submit a kill with nothing killed, which the model rightly refuses.
  def breakdown_night_outcome_options(alive, seat_names)
    [ [ t("game_breakdowns.night_outcomes.miss"), "miss" ] ] +
      alive.map { |seat| [ t("game_breakdowns.night_outcomes.kill_seat", seat: breakdown_seat_label(seat_names, seat)), "kill:#{seat}" ] }
  end

  # A check may target a player who has already left the table (unlike a shot), so every seat is offered.
  def breakdown_check_options(alive, seat_names)
    GameBreakdown::SEAT_NUMBERS.map do |seat|
      label = breakdown_seat_label(seat_names, seat)
      label = t("game_breakdowns.editor.left_seat", seat: label) unless alive.include?(seat)
      [ label, seat.to_s ]
    end
  end

  def breakdown_night_outcome_value(phase)
    return phase.night_outcome unless phase.kill?

    "kill:#{phase.killed_seat}"
  end

  def breakdown_view_metadata(breakdown)
    [
      [ GameBreakdown.human_attribute_name(:played_on), breakdown.played_on || "—" ],
      [ GameBreakdown.human_attribute_name(:video_url), breakdown_video_link(breakdown) ],
      [ GameBreakdown.human_attribute_name(:judge_name), breakdown.judge_name.presence || "—" ],
      [ GameBreakdown.human_attribute_name(:roles_mode), t("game_breakdowns.roles_modes.#{breakdown.roles_mode}") ],
      [ GameBreakdown.human_attribute_name(:game_id), breakdown_game_link(breakdown) ],
      [ GameBreakdown.human_attribute_name(:author), breakdown_author_name(breakdown) ]
    ]
  end

  # A breakdown outlives its author's account: the author is then nil (#1403).
  def breakdown_author_name(breakdown)
    return t("common.deleted_user") unless breakdown.author

    breakdown.author.display_name
  end

  # The video URL is free text a judge typed, so only a real web address becomes a link.
  def breakdown_video_link(breakdown)
    url = breakdown.video_url
    return "—" if url.blank?
    return url unless url.match?(%r{\Ahttps?://}i)

    link_to(url, url, target: "_blank", rel: "noopener noreferrer", class: "vm-link")
  end

  def breakdown_game_link(breakdown)
    return "—" if breakdown.game.nil?

    link_to(breakdown.game.full_name, game_path(breakdown.game), class: "vm-link")
  end

  # One line per night: the morning outcome, then whatever the open-roles table recorded inside it — narrowed to one
  # player when the view is filtered.
  def breakdown_night_summary(phase, seat_names, roles_by_seat, filter: GameBreakdown::SeatFilter::Everything.new)
    outcome = filter.night_outcome?(phase) ? [ breakdown_night_outcome_summary(phase, seat_names) ] : []
    outcome + filter.night_actions(phase).map { |action| breakdown_night_action_summary(action, seat_names, roles_by_seat) }
  end

  def breakdown_night_outcome_summary(phase, seat_names)
    return t("game_breakdowns.view.killed", seat: breakdown_seat_label(seat_names, phase.killed_seat)) if phase.kill?
    return t("game_breakdowns.night_outcomes.miss") if phase.miss?

    t("game_breakdowns.editor.not_recorded")
  end

  def breakdown_night_action_summary(action, seat_names, roles_by_seat)
    return breakdown_shot_summary(action, seat_names) if action.mafia_shot?

    t("game_breakdowns.view.check",
      role: t("game_breakdowns.view.#{action.kind}"),
      seat: breakdown_seat_label(seat_names, action.target_seat),
      result: breakdown_check_result(action.kind, roles_by_seat[action.target_seat]))
  end

  def breakdown_shot_summary(action, seat_names)
    target = action.target_seat
    return t("game_breakdowns.view.tactical_miss", actor: action.actor_seat) if action.tactical_miss?
    return t("game_breakdowns.view.no_shot", actor: action.actor_seat) if target.nil?

    t("game_breakdowns.view.shot", actor: action.actor_seat, target: breakdown_seat_label(seat_names, target))
  end

  def breakdown_roles_by_seat(breakdown)
    breakdown.seats.to_h { |seat| [ seat.number, seat.role_code ] }
  end

  def breakdown_role_seats(breakdown)
    breakdown.seats.group_by(&:role_code).transform_values { |seats| seats.map(&:number) }
  end

  # Every mafia member still in the game shoots; a dead one has nothing to record.
  def breakdown_shooter_seats(role_seats, alive)
    BLACK_ROLES.flat_map { |code| role_seats.fetch(code, []) }.select { |seat| alive.include?(seat) }.sort
  end

  # The don and the sheriff check while they are alive; the role says who they are.
  def breakdown_checker_seat(role_seats, role_code, alive)
    seat = role_seats.fetch(role_code, []).first
    seat if alive.include?(seat)
  end

  # The don learns sheriff / not sheriff, the sheriff learns red / black — both from the target's role.
  def breakdown_check_result(kind, target_role)
    return if target_role.blank?

    t("game_breakdowns.check_results.#{breakdown_check_result_key(kind, target_role)}")
  end

  def breakdown_check_result_key(kind, target_role)
    return target_role == "sheriff" ? "sheriff" : "not_sheriff" if kind == "don_check"

    BLACK_ROLES.include?(target_role) ? "black" : "red"
  end

  def breakdown_night_action(actions, kind, actor_seat)
    actions.find { |action| action.kind == kind && action.actor_seat == actor_seat }
  end

  def breakdown_check_target(action)
    return if action.nil?

    action.target_seat
  end

  def breakdown_shot_value(action)
    return if action.nil?
    return SaveBreakdownNightService::TACTICAL_MISS if action.tactical_miss?

    action.target_seat.nil? ? SaveBreakdownNightService::NO_SHOT : action.target_seat.to_s
  end

  private

  def breakdown_vote_for(result, voter)
    result.round.votes.find { |vote| vote.voter_seat == voter }
  end
end
