# A file a broadcast scene loads: club.js and cover_data.js written from the settings and the table's game, the logo and
# the Telegram code uploaded in the settings, and otherwise the style's file or, when it has none, the default style's.
class BroadcastFilesController < ApplicationController
  include BroadcastSandbox

  # Scenes load their scripts from <script src>, which the cross-origin JavaScript check would refuse. raise: false lets
  # the class body be evaluated again, as code reloading and mutation testing do, once the check is already gone.
  skip_after_action :verify_same_origin_request, raise: false

  # Module scripts and fonts are fetched with CORS, and a sandboxed scene has no origin to match.
  before_action { response.headers["Access-Control-Allow-Origin"] = "*" }

  def show
    table = BroadcastTable.new(table_number, style: BroadcastStyle.find_by!(slug: params[:style]))
    name = params[:name]
    script = table.script(name)
    return send_script(script) if script

    file = table.file(name)
    return head(:not_found) unless file

    send_file_of(file) if stale?(etag: file.blob.checksum, public: true)
  end

  private

  def send_script(script)
    response.headers["Cache-Control"] = "no-store"
    send_data script, type: "text/javascript; charset=utf-8", disposition: :inline
  end

  def send_file_of(file)
    send_data file.download, type: content_type(file), disposition: :inline
  end

  # A style file is served as its extension says; an image of the settings as it was detected on upload.
  def content_type(file)
    type = file.record.is_a?(BroadcastStyle) ? BroadcastStyle.content_type_for(file.filename.to_s) : file.content_type
    type.start_with?("text/") ? "#{type}; charset=utf-8" : type
  end
end
