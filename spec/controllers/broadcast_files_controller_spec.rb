require "rails_helper"

# Without the middleware of a request spec, which would count the body itself, these check what the controller hands
# the server: a file streamed from the storage in chunks, with its length known before the first chunk is sent.
RSpec.describe BroadcastFilesController, type: :controller do
  let_it_be(:style) { create(:broadcast_style, slug: "zima", fixtures: %w[winter/photo.jpg]) }

  let(:photo) { Rails.root.join("spec/fixtures/files/broadcast/winter/photo.jpg").binread }

  describe "GET #show of a whole file" do
    before { get :show, params: { number: 1, style: "zima", name: "photo.jpg" } }

    it "streams the file instead of reading it into one string" do
      expect(controller.response_body).to be_an(Enumerator)
    end

    it { expect(controller.response_body.to_a.join.b).to eq(photo) }
    it { expect(response.headers["Content-Length"]).to eq(photo.bytesize.to_s) }
  end
end
