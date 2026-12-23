# The exceptions app's answer under /api/: a path no route matches, a body that is not JSON and an exception no API
# controller rescues answer the error envelope, as the controllers do, so a client parses every error. The status
# comes from the path the exceptions app is called with ("/404"); the code and message are its standard name, never
# the exception's, so nothing internal leaks.
class Api::ErrorsController < ActionController::API
  include Api::ErrorEnvelope

  def show
    status = request.path_parameters[:code].to_i
    forbid_caching
    render_error(status, Rack::Utils::SYMBOL_TO_STATUS_CODE.key(status), Rack::Utils::HTTP_STATUS_CODES.fetch(status))
  end
end
