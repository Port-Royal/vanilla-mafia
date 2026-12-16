# The version of what a table's scenes show. An open scene polls it and reloads once it changes: after a style switch,
# a settings change, or a new game or judge at the table.
class BroadcastStatesController < ApplicationController
  include BroadcastPreferences

  def show
    # The scenes are sandboxed and have no origin to match.
    response.headers["Access-Control-Allow-Origin"] = "*"
    response.headers["Cache-Control"] = "no-store"
    render json: { version: BroadcastTable.new(params[:number].to_i).version }
  end
end
