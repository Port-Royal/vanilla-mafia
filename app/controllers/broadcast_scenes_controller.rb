# A broadcast scene for an OBS Browser source: the <scene>.html page of the broadcast style, for table 1 or the table in
# the address. Open to everyone like the overlays, since OBS cannot sign in. A scene no style has is not found: in
# production the site's 404 page answers, outside the sandbox, so OBS shows that instead of a blank browser error.
class BroadcastScenesController < ApplicationController
  include BroadcastSandbox
  include BroadcastPreferences

  def show
    table = BroadcastTable.new(table_number)
    scene = table.scene(params[:scene])
    raise ActiveRecord::RecordNotFound unless scene

    page = BroadcastScenePage.new(scene.download, base_href: files_path(table), state_url: broadcast_state_path(table.number),
                                                  version: table.version)
    response.headers["Cache-Control"] = "no-store"
    send_data page.to_s, type: "text/html; charset=utf-8", disposition: :inline
  end

  private

  # The folder the page's relative addresses resolve in: the files of the style on air, for this table.
  def files_path(table)
    "#{root_path}broadcast/tables/#{table.number}/styles/#{table.style.slug}/files/"
  end
end
