require "rails_helper"

RSpec.describe "Broadcast style files" do
  let_it_be(:fallback) { create(:broadcast_style, :fallback, slug: "klassika", fixtures: %w[classic/soon.html classic/logo.png classic/style.css]) }
  let_it_be(:winter) { create(:broadcast_style, slug: "zima", fixtures: %w[winter/soon.html winter/snow.js winter/club.js winter/photo.jpg]) }
  let_it_be(:season) { create(:competition, :season, name: "Сезон 6") }
  let_it_be(:series) { create(:competition, :series, name: "Серия 1", parent: season) }

  let(:body) { response.body }
  let(:fixture) { ->(path) { Rails.root.join("spec/fixtures/files/broadcast", path).binread } }

  describe "an uploaded file" do
    before { get broadcast_file_path(1, "zima", "snow.js") }

    it { expect(response).to have_http_status(:ok) }
    it { expect(body).to eq(fixture.("winter/snow.js")) }
    it { expect(response.headers["Content-Type"]).to eq("text/javascript; charset=utf-8") }
    it { expect(response.headers["Content-Disposition"]).to start_with("inline") }
    it { expect(response.headers["Content-Security-Policy"]).to eq(BroadcastSandbox::POLICY) }
    it { expect(response.headers["X-Content-Type-Options"]).to eq("nosniff") }
    it { expect(response.headers["Access-Control-Allow-Origin"]).to eq("*") }
    it { expect(response.headers["ETag"]).to be_present }
  end

  describe "an image" do
    before { get broadcast_file_path(1, "zima", "photo.jpg") }

    it { expect(response.headers["Content-Type"]).to eq("image/jpeg") }
    it { expect(body.b).to eq(fixture.("winter/photo.jpg")) }
    it { expect(response.headers["Content-Length"]).to eq(fixture.("winter/photo.jpg").bytesize.to_s) }

    it "tells the browser it may ask for a part, as a looping video does" do
      expect(response.headers["Accept-Ranges"]).to eq("bytes")
    end
  end

  # OBS seeks and loops videos and sounds by asking for parts of the file.
  describe "a part of a file" do
    let(:name) { "photo.jpg" }
    let(:size) { fixture.("winter/photo.jpg").bytesize }

    before { get broadcast_file_path(1, "zima", name), headers: { "Range" => range } }

    context "with one range" do
      let(:range) { "bytes=2-5" }

      it { expect(response).to have_http_status(:partial_content) }
      it { expect(body.b).to eq(fixture.("winter/photo.jpg").byteslice(2, 4)) }
      it { expect(response.headers["Content-Range"]).to eq("bytes 2-5/#{size}") }
      it { expect(response.headers["Content-Length"]).to eq("4") }
      it { expect(response.headers["Content-Type"]).to eq("image/jpeg") }
      it { expect(response.headers["Content-Disposition"]).to start_with("inline") }
      it { expect(response.headers["Content-Security-Policy"]).to eq(BroadcastSandbox::POLICY) }
      it { expect(response.headers["Access-Control-Allow-Origin"]).to eq("*") }
      it { expect(response.headers["Accept-Ranges"]).to eq("bytes") }
      it { expect(response.headers["ETag"]).to be_present }
    end

    context "with the end of the file" do
      let(:range) { "bytes=-3" }

      it { expect([ response.status, body.b ]).to eq([ 206, fixture.("winter/photo.jpg").byteslice(-3, 3) ]) }
    end

    context "with a text file" do
      let(:name) { "snow.js" }
      let(:range) { "bytes=0-2" }

      it { expect([ body, response.headers["Content-Type"] ]).to eq([ fixture.("winter/snow.js")[0, 3], "text/javascript; charset=utf-8" ]) }
    end

    context "with a range past the end" do
      let(:range) { "bytes=#{size}-" }

      it { expect(response).to have_http_status(:range_not_satisfiable) }
      it { expect(response.headers["Content-Range"]).to eq("bytes */#{size}") }
    end

    context "with two ranges" do
      let(:range) { "bytes=0-1,4-5" }

      it "sends the whole file" do
        expect([ response.status, body.b ]).to eq([ 200, fixture.("winter/photo.jpg") ])
      end
    end

    context "with a range the server does not understand" do
      let(:range) { "lines=1-2" }

      it { expect([ response.status, body.b ]).to eq([ 200, fixture.("winter/photo.jpg") ]) }
    end
  end

  describe "a stylesheet of the default style" do
    before { get broadcast_file_path(1, "zima", "style.css") }

    it { expect([ body, response.headers["Content-Type"] ]).to eq([ fixture.("classic/style.css"), "text/css; charset=utf-8" ]) }
  end

  describe "a scene page opened as a file" do
    before { get broadcast_file_path(1, "zima", "soon.html") }

    it { expect([ body, response.headers["Content-Security-Policy"] ]).to eq([ fixture.("winter/soon.html"), BroadcastSandbox::POLICY ]) }
  end

  describe "a file the browser has" do
    let(:downloads) { [] }

    before do
      get broadcast_file_path(1, "zima", "snow.js")
      etag = response.headers["ETag"]
      ActiveSupport::Notifications.subscribed(->(*) { downloads << :download }, "service_download.active_storage") do
        get broadcast_file_path(1, "zima", "snow.js"), headers: { "If-None-Match" => etag }
      end
    end

    it { expect(response).to have_http_status(:not_modified) }
    it { expect(response.headers["Cache-Control"]).to include("public") }

    it "is not read from the storage again" do
      expect(downloads).to be_empty
    end
  end

  describe "a file of neither style" do
    before { get broadcast_file_path(1, "zima", "missing.png") }

    it { expect(response).to have_http_status(:not_found) }

    # A script, image or font nobody looks at: the site's 404 page would only be downloaded and thrown away.
    it { expect(response.body).to be_empty }
  end

  describe "a style that is not there" do
    before { get broadcast_file_path(1, "summer", "style.css") }

    it "does not fall back on the default style" do
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "a script uploaded as application/javascript" do
    before do
      winter.files.attach(io: StringIO.new("let a = 1;"), filename: "old.js", content_type: "application/javascript", identify: false)
      get broadcast_file_path(1, "zima", "old.js")
    end

    it "is served as its extension says" do
      expect(response.headers["Content-Type"]).to eq("text/javascript; charset=utf-8")
    end
  end

  describe "a file asked for with the tag of another" do
    before do
      get broadcast_file_path(1, "zima", "style.css")
      etag = response.headers["ETag"]
      get broadcast_file_path(1, "zima", "snow.js"), headers: { "If-None-Match" => etag }
    end

    it { expect(response).to have_http_status(:ok) }
  end

  describe "the generated club.js" do
    let_it_be(:settings) do
      create(:broadcast_setting, club_name: %(Чи"Мафия</script>), city: "Чиангмай", telegram: "@ru_chimafia",
                                 season_line: "Сезон 6 · «Зимний»", start_time: "16:40")
    end
    let_it_be(:game) { create(:game, competition: series, table_number: 2, played_on: Date.current, judge: %(Маринад"; alert(1); //), game_number: 4) }

    before { get broadcast_file_path(2, "zima", "club.js") }

    it "wins over the uploaded file of that name" do
      expect(body).to eq(BroadcastTable.new(2).script("club.js"))
    end

    it { expect(body).to include('const CLUB = {"name":"Чи\"Мафия\u003c/script\u003e","city":"Чиангмай","telegram":"@ru_chimafia","season":"Сезон 6 · «Зимний»"};') }
    it { expect(body).to include('"judge":"Маринад\"; alert(1); //"', '"table":"2"', '"game":"4"', '"stage":"Серия 1"', '"season":"Сезон 6"', '"start":"16:40"') }
    it { expect(response.headers["Content-Type"]).to eq("text/javascript; charset=utf-8") }
    it { expect(response.headers["Cache-Control"]).to eq("no-store") }
    it { expect(response.headers["Content-Disposition"]).to start_with("inline") }
    it { expect(response.headers["Content-Security-Policy"]).to eq(BroadcastSandbox::POLICY) }
  end

  describe "the generated club.js asked for by someone with preferences of their own" do
    let_it_be(:settings) { create(:broadcast_setting, competition: series) }
    let_it_be(:admin) { create(:user, :admin, locale: "en") }

    let(:scripts) { [] }

    before do
      # Already the next day in Kiritimati.
      travel_to Time.utc(2026, 12, 16, 20)
      sign_in admin
      cookies[:tz] = "Pacific/Kiritimati"
      get root_path
      get broadcast_file_path(1, "klassika", "club.js")
      scripts << body
      sign_out admin
      cookies.delete(:tz)
      get broadcast_file_path(1, "klassika", "club.js")
      scripts << body
    end

    it "is the script every scene gets" do
      expect(scripts.first).to eq(scripts.last)
    end

    it { expect(scripts.first).to include('"kind":"Серия"', '"date":"16.12.2026"') }
  end

  describe "the generated cover_data.js" do
    let_it_be(:settings) { create(:broadcast_setting, competition: series, start_time: "18:00") }

    before { get broadcast_file_path(1, "klassika", "cover_data.js") }

    it do
      expect(body).to eq(%(window.COVER = {"type":"Серия 1","title":"#{Date.current.strftime('%d.%m.%Y')}","time":"18:00","judge":"","subtitle":"Сезон 6"};\n))
    end
  end

  describe "the logo from the settings" do
    let_it_be(:settings) { create(:broadcast_setting) }

    before do
      # Served as the photo it is, not as its name says.
      settings.logo.attach(io: StringIO.new(fixture.("winter/photo.jpg")), filename: "club.webp")
      get broadcast_file_path(1, "klassika", "logo.png")
    end

    it { expect([ body.b, response.headers["Content-Type"] ]).to eq([ fixture.("winter/photo.jpg"), "image/jpeg" ]) }
  end

  describe "the logo without one in the settings" do
    before { get broadcast_file_path(1, "klassika", "logo.png") }

    it { expect([ body.b, response.headers["Content-Type"] ]).to eq([ fixture.("classic/logo.png"), "image/png" ]) }
  end
end
