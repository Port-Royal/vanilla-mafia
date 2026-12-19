# The paper protocol to print for the club's records, for a game the live protocol kept to its result. The judge
# routes admit only users who can manage protocols, as for the protocol pages; any other game has no such sheet.
class Judge::PaperProtocolsController < ApplicationController
  layout "print"

  def show
    @game = Game.find_by!(slug: params[:id])
    raise ActiveRecord::RecordNotFound unless PaperProtocol.available?(@game)

    @paper = PaperProtocol.new(@game)
  end
end
