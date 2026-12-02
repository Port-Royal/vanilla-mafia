# The host state MafHost reports for the overlay: the phase, the timer and whose speech it is. A write like the journal
# writes, through GameHostStateService; a retry of a state already stored answers `applied: false`.
class Api::V1::GameHostStatesController < Api::V1::BaseController
  include Api::V1::JournalWrites

  rescue_from(GameHostStateService::Invalid) do |error|
    render_error(:unprocessable_content, "invalid_host_state", error.message, { errors: error.errors })
  end

  def update
    result = GameHostStateService.new(@game, sender: writer_sender, rules_version:).report(host_state_attributes)
    render json: { applied: result.applied, host_state: result.host_state.as_api }
  end

  private

  # A timer that is an object keeps the contract's keys only, since the state goes to the public overlay; anything
  # else is left as sent, for the validation to refuse. A missing timer is no timer.
  def host_state_attributes
    timer = params[:timer]
    timer = timer.permit(*GameHostState::TIMER_KEYS).to_h if timer.is_a?(ActionController::Parameters)
    { phase: params[:phase], timer:, speaker_seat: params[:speaker_seat], sent_at: params[:sent_at] }
  end
end
