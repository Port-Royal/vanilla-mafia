# A file a broadcast scene loads: club.js and cover_data.js written from the settings and the table's game, the logo and
# the Telegram code uploaded in the settings, and otherwise the style's file or, when it has none, the default style's.
class BroadcastFilesController < ApplicationController
  include BroadcastSandbox
  include BroadcastPreferences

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

  # Streamed from the storage, or the one part asked for: OBS seeks and loops videos and sounds by asking for parts. A
  # request for several parts, or one the server does not understand, gets the whole file, as HTTP allows.
  def send_file_of(file)
    blob = file.blob
    response.headers["Accept-Ranges"] = "bytes"
    ranges = Rack::Utils.get_byte_ranges(request.headers["Range"], blob.byte_size)
    return send_whole(blob, content_type(file)) unless ranges && ranges.size <= 1

    range = ranges.first
    return refuse_range(blob) unless range

    send_part(blob, range, content_type(file))
  end

  def send_whole(blob, type)
    send_file_headers!(type:, disposition: :inline)
    response.headers["Content-Length"] = blob.byte_size.to_s
    self.response_body = Enumerator.new { |body| blob.download { |chunk| body << chunk } }
  end

  def send_part(blob, range, type)
    response.headers["Content-Range"] = "bytes #{range.begin}-#{range.end}/#{blob.byte_size}"
    send_data blob.download_chunk(range), type:, disposition: :inline, status: :partial_content
  end

  def refuse_range(blob)
    response.headers["Content-Range"] = "bytes */#{blob.byte_size}"
    head :range_not_satisfiable
  end

  # A style file is served as its extension says; an image of the settings as it was detected on upload.
  def content_type(file)
    type = file.record.is_a?(BroadcastStyle) ? BroadcastStyle.content_type_for(file.filename.to_s) : file.content_type
    type.start_with?("text/") ? "#{type}; charset=utf-8" : type
  end
end
