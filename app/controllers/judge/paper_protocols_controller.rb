# The paper protocol to print for the club's records, for a game the live protocol kept to its result. Only judges and
# admins open it, as the protocol pages; any other game has no such sheet.
class Judge::PaperProtocolsController < ApplicationController
  include ProtocolAccess

  layout "print"

  def show
    @game = Game.find_by!(slug: params[:id])
    raise ActiveRecord::RecordNotFound unless PaperProtocol.available?(@game)

    @paper = PaperProtocol.new(@game)
  end
end
