require "rails_helper"

RSpec.describe DefaultBroadcastStyles do
  let(:root) { Rails.root.join("db/data/broadcast_styles") }
  let(:settings) { BroadcastSetting.current }
  let(:style_rows) { BroadcastStyle.ordered.map { |style| [ style.slug, style.name, style.position, style.fallback ] } }
  let(:files) { BroadcastStyle.ordered.to_h { |style| [ style.slug, style.files.map { |file| file.filename.to_s }.sort ] } }
  let(:pages) { %w[break.html cover.html night.html soon.html tech.html] }
  let(:club) { { "club_name" => "ЧиМафия", "city" => "Чиангмай", "telegram" => "@ru_chimafia", "season_line" => "Сезон 6 · «Зимний»" } }

  describe ".call" do
    context "on a site with no styles and no settings" do
      before_all { described_class.call }

      it "creates the club's three styles, the classic one lending its files to the others" do
        expect(style_rows).to eq([ [ "classic", "Классика", 1, true ], [ "gold", "Цвета клуба", 2, false ], [ "winter", "Зимний сезон", 3, false ] ])
      end

      it "gives the classic style the pages and the files every style shares" do
        expect(files.fetch("classic")).to eq((pages + %w[club_art.webp logo.png snow.js telegram.png]).sort)
      end

      it "gives the other styles only their own pages" do
        expect(files.values_at("gold", "winter")).to eq([ pages, pages ])
      end

      it "uploads the files as they are in db/data" do
        BroadcastStyle.find_each do |style|
          style.files.each { |file| expect(file.download).to eq(root.join(style.slug, file.filename.to_s).binread) }
        end
      end

      it { expect(BroadcastStyle.all).to all(be_valid) }
      it { expect(settings).to be_persisted }
      it { expect(settings.active_style.slug).to eq("winter") }
      it { expect(settings.attributes.slice(*club.keys)).to eq(club) }
      it { expect(BroadcastTable.new(1).scene_names).to eq(%w[break cover night soon tech]) }
      it { expect(BroadcastTable.new(1).scene("soon").download.force_encoding(Encoding::UTF_8)).to include("зимний сезон") }
    end

    context "when run a second time" do
      before_all do
        described_class.call
        described_class.call
      end

      it { expect(BroadcastStyle.count).to eq(3) }
      it { expect(ActiveStorage::Attachment.where(record_type: "BroadcastStyle").count).to eq(19) }
    end

    context "when a style with one of the slugs is already there" do
      let_it_be(:gold) { create(:broadcast_style, name: "Золото", slug: "gold", position: 7, fixtures: %w[winter/soon.html]) }

      before { described_class.call }

      it "leaves the admin's style as it is" do
        expect([ gold.reload.name, gold.position, files.fetch("gold") ]).to eq([ "Золото", 7, [ "soon.html" ] ])
      end

      it { expect(files.keys).to contain_exactly("classic", "gold", "winter") }
      it { expect(gold.files.first.download).to eq(Rails.root.join("spec/fixtures/files/broadcast/winter/soon.html").binread) }
    end

    context "when a classic style is there but not the default" do
      let_it_be(:classic) { create(:broadcast_style, name: "Классика", slug: "classic") }

      before { described_class.call }

      it "leaves the site without a default style, as the admin left it" do
        expect(BroadcastStyle.fallback_style).to be_nil
      end
    end

    context "when a shipped file cannot be stored" do
      before { stub_const("BroadcastStyle::MAX_FILE_SIZE", 1) }

      it { expect { described_class.call }.to raise_error(ActiveRecord::RecordInvalid) }
    end

    # The rows would otherwise be saved without their files, and a run after the failure would skip them as there.
    context "when the storage fails while the files are uploaded" do
      let(:uploads) { [] }

      before do
        service = ActiveStorage::Blob.service
        allow(service).to receive(:upload).and_wrap_original do |original, *args, **options|
          uploads << args.first
          raise Errno::ENOSPC if uploads.size > 12

          original.call(*args, **options)
        end
      end

      it "saves no style at all" do
        expect { described_class.call }.to raise_error(Errno::ENOSPC)
        expect(BroadcastStyle.count).to eq(0)
      end
    end

    context "when the admin already made another style the default" do
      let_it_be(:mine) { create(:broadcast_style, :fallback, slug: "mine") }

      before { described_class.call }

      it { expect(BroadcastStyle.fallback_style).to eq(mine) }
      it { expect(BroadcastStyle.find_by!(slug: "classic").fallback).to be(false) }
    end

    context "when the settings already have a style on air" do
      let_it_be(:mine) { create(:broadcast_style, slug: "mine") }
      let_it_be(:saved) { create(:broadcast_setting, active_style: mine) }

      before { described_class.call }

      it { expect(settings.active_style).to eq(mine) }
      it { expect(BroadcastStyle.fallback_style.slug).to eq("classic") }
    end

    # Whoever saved the settings chose what they hold, an empty style or club name included; seeding again must not undo it.
    context "when the settings are already saved" do
      let_it_be(:saved) { create(:broadcast_setting, club_name: "Vanilla", city: "") }

      before { described_class.call }

      it { expect(BroadcastSetting.count).to eq(1) }
      it { expect(settings.active_style).to be_nil }

      it "leaves the club details as they were saved" do
        expect(settings.attributes.slice(*club.keys)).to eq("club_name" => "Vanilla", "city" => "", "telegram" => nil, "season_line" => nil)
      end
    end
  end

  # The pages are served in the scene sandbox, which loads nothing from other sites, and filled by the generated club.js.
  describe "the shipped files" do
    let(:sources) { root.glob("*/*.{html,js}").to_h { |path| [ path.relative_path_from(root).to_s, path.read ] } }

    it "leave the files the site writes itself to the site" do
      expect(root.glob("*/*").map { |path| path.basename.to_s }).not_to include(*BroadcastTable::SCRIPTS.keys)
    end

    it "load nothing from other sites" do
      expect(sources.select { |_path, source| source.match?(%r{https?:|//[a-z]|@import}i) }.keys).to eq([])
    end

    it "mark elements only with keys the site fills" do
      keys = sources.values.flat_map { |source| source.scan(/data-(club|info)="([^"]+)"/) }.uniq
      expect(keys - BroadcastTable::CLUB_KEYS.map { |key| [ "club", key ] } - BroadcastTable::INFO_KEYS.map { |key| [ "info", key ] }).to eq([])
    end

    it "have every file a style may hold" do
      expect(root.glob("*/*").reject { |path| path.basename.to_s.match?(BroadcastStyle::FILE_NAME_FORMAT) && BroadcastStyle::CONTENT_TYPES.key?(BroadcastStyle.extension(path.basename.to_s)) }).to eq([])
    end
  end
end
