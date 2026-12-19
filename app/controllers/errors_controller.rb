class ErrorsController < ActionController::Base
  # An OBS source keeps the page it opened, so a broadcast scene that is not there yet reloads until it is uploaded.
  BROADCAST_PATH = %r{\A/broadcast/}
  BROADCAST_REFRESH = 30

  layout "application"

  def show
    allowed_codes = %w[404 422 500]
    requested_code = request.path_parameters[:code].to_s
    @code = allowed_codes.include?(requested_code) ? requested_code : "500"
    @refresh = BROADCAST_REFRESH if request.original_fullpath.match?(BROADCAST_PATH)

    render status: @code
  end
end
