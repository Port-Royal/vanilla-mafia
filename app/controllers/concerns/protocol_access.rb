# The judge's protocol pages: judges and admins only. The judge routes already admit no one else; each controller checks
# again, so a route moved out of that block stays closed.
module ProtocolAccess
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_user!
    before_action :require_protocol_access!
  end

  private

  def require_protocol_access!
    head :not_found unless current_user.can_manage_protocols?
  end
end
