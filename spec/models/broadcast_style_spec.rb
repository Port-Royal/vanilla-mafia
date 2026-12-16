require "rails_helper"

RSpec.describe BroadcastStyle do
  def upload(name, body = "x")
    { io: StringIO.new(body), filename: name }
  end

  describe "validations" do
    subject { build(:broadcast_style, slug: "zima") }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_uniqueness_of(:slug).ignoring_case_sensitivity }
  end

  describe "#slug" do
    let(:style) { create(:broadcast_style, name: "Зима", slug:) }

    context "when it is blank" do
      let(:slug) { nil }

      it { expect(style.slug).to eq("zima") }
    end

    context "when it is given with capitals and spaces" do
      let(:slug) { " Gold " }

      it { expect(style.slug).to eq("gold") }
    end

    context "when it has characters an address cannot carry" do
      let(:style) { build(:broadcast_style, slug: "зима 2") }

      it { expect(style).not_to be_valid }
    end
  end

  describe "files" do
    let(:style) { build(:broadcast_style) }
    let(:errors) { style.errors[:files] }

    before do
      files.each { |file| style.files.attach(file) }
      style.validate
    end

    context "with the files of a local scene folder" do
      let(:files) do
        [
          upload("soon.html", "<!doctype html><p>soon</p>"), upload("snow.js", "let a = 1;"), upload("style.css", "p{}"),
          upload("club_art.webp", "RIFF\x00\x00\x00\x00WEBPVP8 ".b),
          upload("logo.png", Rails.root.join("spec/fixtures/files/broadcast/classic/logo.png").binread),
          upload("jquery.min.js", "let b = 2;")
        ]
      end

      it { expect(errors).to be_empty }
    end

    context "with a space in the name" do
      let(:files) { [ upload("my style.css") ] }

      it { expect(errors).to eq([ I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_name", name: "my style.css") ]) }
    end

    context "with a hidden file" do
      let(:files) { [ upload(".htaccess.css") ] }

      it { expect(errors).to include(I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_name", name: ".htaccess.css")) }
    end

    context "with capital letters" do
      let(:files) { [ upload("Soon.html", "<p>x</p>") ] }

      it { expect(errors).to include(I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_name", name: "Soon.html")) }
    end

    context "with a bad name and a type the scenes cannot use" do
      let(:files) { [ upload("My.exe", "MZ") ] }

      it "reports the name alone" do
        expect(errors).to eq([ I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_name", name: "My.exe") ])
      end
    end

    context "with two dots in a row" do
      let(:files) { [ upload("a..css") ] }

      it { expect(errors).to include(I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_name", name: "a..css")) }
    end

    context "without an extension" do
      let(:files) { [ upload("readme") ] }

      it { expect(errors).to include(I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_name", name: "readme")) }
    end

    context "with a type the scenes cannot use" do
      let(:files) { [ upload("run.exe", "MZ") ] }

      it { expect(errors).to eq([ I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_type", name: "run.exe") ]) }
    end

    context "with content that is not what its name says" do
      let(:files) { [ upload("logo.png", "<html><body>not an image</body></html>") ] }

      it { expect(errors).to eq([ I18n.t("activerecord.errors.models.broadcast_style.attributes.files.content_type", name: "logo.png") ]) }
    end

    context "when content that is not what its name says is too large as well" do
      let(:files) { [ upload("logo.png", "<html><body>#{'a' * described_class::MAX_FILE_SIZE}</body></html>") ] }

      it "reports the content alone" do
        expect(errors).to eq([ I18n.t("activerecord.errors.models.broadcast_style.attributes.files.content_type", name: "logo.png") ])
      end
    end

    context "when a file is too large" do
      let(:files) { [ upload("big.css", "a" * (described_class::MAX_FILE_SIZE + 1)) ] }

      it do
        expect(errors).to eq([ I18n.t("activerecord.errors.models.broadcast_style.attributes.files.file_size",
                                      name: "big.css", count: described_class::MAX_FILE_SIZE / 1.megabyte) ])
      end
    end

    context "when a file is just at the size limit" do
      let(:files) { [ upload("big.css", "a" * described_class::MAX_FILE_SIZE) ] }

      it { expect(errors).to be_empty }
    end
  end

  describe "two saved files of one name" do
    let(:style) { create(:broadcast_style, fixtures: %w[classic/soon.html classic/night.html]) }
    let(:duplicate) { ->(name) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new("<p>b</p>"), filename: name) } }
    let(:message) { ->(name) { I18n.t("activerecord.errors.models.broadcast_style.attributes.files.duplicate", name:) } }

    before do
      %w[soon.html night.html].each { |name| ActiveStorage::Attachment.create!(record: style, name: "files", blob: duplicate.(name)) }
      style.reload.validate
    end

    it { expect(style.errors[:files]).to eq([ message.("soon.html"), message.("night.html") ]) }
  end

  describe "the types a style takes" do
    let(:style) { build(:broadcast_style) }

    {
      "a.html" => "text/html", "a.js" => "text/javascript", "b.js" => "application/javascript", "c.js" => "application/x-javascript",
      "a.css" => "text/css", "a.json" => "application/json", "a.svg" => "image/svg+xml", "a.png" => "image/png",
      "a.jpg" => "image/jpeg", "a.jpeg" => "image/jpeg", "a.webp" => "image/webp", "a.gif" => "image/gif",
      "a.woff" => "font/woff", "a.woff2" => "font/woff2", "a.ttf" => "font/ttf", "a.otf" => "font/otf",
      "a.mp3" => "audio/mpeg", "a.mp4" => "video/mp4", "a.webm" => "video/webm"
    }.each do |name, content_type|
      context "with #{name} detected as #{content_type}" do
        before do
          style.files.attach(io: StringIO.new("x"), filename: name, content_type:, identify: false)
          style.validate
        end

        it { expect(style.errors[:files]).to be_empty }
      end
    end

    it { expect(described_class::MAX_FILE_SIZE).to eq(10.megabytes) }
  end

  describe "#files=" do
    let(:style) { create(:broadcast_style, fixtures: %w[classic/soon.html classic/night.html]) }
    let(:upload_again) do
      Rack::Test::UploadedFile.new(StringIO.new("<p>new soon</p>"), "text/html", original_filename: "soon.html")
    end

    before do
      style.update!(files: style.files.blobs + [ upload_again ])
      style.reload
    end

    it "replaces the file of the same name with the new one" do
      expect(style.files.map { |file| [ file.filename.to_s, file.download ] })
        .to contain_exactly([ "night.html", Rails.root.join("spec/fixtures/files/broadcast/classic/night.html").read ], [ "soon.html", "<p>new soon</p>" ])
    end
  end

  describe "#files= with two new files" do
    let(:style) { create(:broadcast_style) }

    before do
      style.update!(files: [ upload("b.css"), upload("a.css") ])
      style.reload
    end

    it "keeps them in the order they were given" do
      expect(style.files.map { |file| file.filename.to_s }).to eq(%w[b.css a.css])
    end
  end

  describe "#files= with a single file" do
    let(:style) { create(:broadcast_style) }

    before { style.update!(files: upload("a.css")) }

    it { expect(style.reload.files.map { |file| file.filename.to_s }).to eq(%w[a.css]) }
  end

  describe "#files= with a forged blob id" do
    let(:style) { create(:broadcast_style) }

    it { expect { style.files = [ "forged" ] }.to raise_error(ActiveSupport::MessageVerifier::InvalidSignature) }
  end

  describe "#files= with a hash and a signed blob id" do
    let(:style) { create(:broadcast_style) }
    let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new("<p>old</p>"), filename: "soon.html") }

    before do
      style.update!(files: [ blob.signed_id, upload("soon.html", "<p>new</p>") ])
      style.reload
    end

    it { expect(style.files.map(&:download)).to eq([ "<p>new</p>" ]) }
  end

  describe "#file" do
    let_it_be(:style) { create(:broadcast_style, fixtures: %w[classic/soon.html classic/logo.png]) }

    it { expect(style.file("logo.png").filename.to_s).to eq("logo.png") }
    it { expect(style.file("night.html")).to be_nil }
    it { expect(style.file("LOGO.PNG")).to be_nil }
  end

  describe "#scene_names" do
    let_it_be(:style) { create(:broadcast_style, fixtures: %w[classic/soon.html classic/night.html classic/logo.png classic/style.css]) }

    before { style.files.attach(upload("intro.v2.html", "<p>x</p>")) }

    it "lists the pages that can be opened as scenes, by name" do
      expect(style.scene_names).to eq(%w[night soon])
    end
  end

  # Every public scene and file looks up the active style and the fallback, so neither may read a query per file.
  describe "the queries a lookup runs" do
    include SqlQueries

    let_it_be(:style) { create(:broadcast_style, fixtures: %w[classic/soon.html classic/night.html classic/logo.png classic/style.css]) }

    let!(:loaded) { described_class.find(style.id) }

    context "when a file is found" do
      let(:file) { loaded.file("logo.png") }
      let!(:queries) { queries_during { file } }

      it { expect(queries.size).to eq(1) }
      it { expect(queries_during { [ file.blob.checksum, file.record ] }).to be_empty }
      it { expect([ file.filename.to_s, file.record ]).to eq([ "logo.png", style ]) }
    end

    context "when the scenes are listed" do
      let!(:queries) { queries_during { loaded.scene_names } }

      it { expect(queries.size).to eq(2) }
    end
  end

  describe ".fallback_style" do
    context "when a style is marked" do
      let_it_be(:other) { create(:broadcast_style) }
      let_it_be(:fallback) { create(:broadcast_style, :fallback) }

      it { expect(described_class.fallback_style).to eq(fallback) }
    end

    context "when none is" do
      let_it_be(:other) { create(:broadcast_style) }

      it { expect(described_class.fallback_style).to be_nil }
    end
  end

  describe "marking another style as the fallback" do
    let!(:previous) { create(:broadcast_style, :fallback) }
    let!(:other) { create(:broadcast_style) }
    let!(:style) { create(:broadcast_style) }

    before { style.update!(fallback: true) }

    it { expect([ previous.reload.fallback, other.reload.fallback, style.reload.fallback ]).to eq([ false, false, true ]) }
  end

  describe "saving another style" do
    let!(:fallback) { create(:broadcast_style, :fallback) }
    let!(:style) { create(:broadcast_style) }

    before { style.update!(name: "Новое имя") }

    it { expect(fallback.reload.fallback).to be(true) }
  end

  describe "saving the fallback style again" do
    let!(:style) { create(:broadcast_style, :fallback) }

    it { expect { style.update!(name: "Новое имя") }.not_to(change { style.reload.fallback }) }
  end

  describe ".ordered" do
    let_it_be(:second) { create(:broadcast_style, position: 2) }
    let_it_be(:first) { create(:broadcast_style, position: 1) }
    let_it_be(:also_first) { create(:broadcast_style, position: 1) }

    it { expect(described_class.ordered).to eq([ first, also_first, second ]) }
    it { expect(described_class.ordered.reverse_order).to eq([ second, also_first, first ]) }
  end

  describe ".content_type_for" do
    it { expect(described_class.content_type_for("soon.html")).to eq("text/html") }
    it { expect(described_class.content_type_for("snow.js")).to eq("text/javascript") }
    it { expect(described_class.content_type_for("art.webp")).to eq("image/webp") }
    it { expect(described_class.content_type_for("jquery.min.js")).to eq("text/javascript") }
  end
end
