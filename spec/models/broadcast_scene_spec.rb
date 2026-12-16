require "rails_helper"

RSpec.describe BroadcastScene do
  describe "associations" do
    it { is_expected.to belong_to(:broadcast_scene_set).inverse_of(:scenes) }
  end

  describe "validations" do
    subject { create(:broadcast_scene) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_uniqueness_of(:name).scoped_to(:broadcast_scene_set_id) }
    it { is_expected.to validate_uniqueness_of(:slug).scoped_to(:broadcast_scene_set_id).ignoring_case_sensitivity }
    it { is_expected.to allow_value("break", "game-2", "a").for(:slug) }
    it { is_expected.not_to allow_value("big break", "пауза", "-break", "break-", "a--b", "a/b", "a_b").for(:slug) }
  end

  describe "slug" do
    let_it_be(:scene_set) { create(:broadcast_scene_set) }

    context "when left blank" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "Перерыв") }

      it { expect(scene.slug).to eq("pereryv") }
    end

    context "when given" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "Перерыв", slug: "break") }

      it { expect(scene.slug).to eq("break") }
    end

    context "when typed with capitals and spaces around it" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, slug: " Big-Break  ") }

      it { expect(scene.slug).to eq("big-break") }
    end

    context "when the name has underscores" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "_Big__break_") }

      it { expect(scene.slug).to eq("big-break") }
    end

    context "when the name has no letters to make a slug of" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "!!!") }

      it { expect(scene.slug).to match(/\A[0-9a-f]{4}\z/) }
    end

    context "when made in English" do
      let(:scene) { I18n.with_locale(:en) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "Перерыв") } }

      it { expect(scene.slug).to eq("pereryv") }
    end

    [ nil, "   " ].each do |name|
      context "when the name is #{name.inspect}" do
        let(:scene) { build(:broadcast_scene, broadcast_scene_set: scene_set, name:) }

        before { scene.valid? }

        it { expect(scene.slug).to be_nil }
      end
    end

    context "when the name is only underscores" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "___") }

      it { expect(scene.slug).to match(/\A[0-9a-f]{4}\z/) }
    end

    context "when another set has a scene of the same name" do
      let_it_be(:other) { create(:broadcast_scene, name: "Перерыв") }

      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "Перерыв") }

      it { expect(scene.slug).to eq(other.slug) }
    end
  end

  describe "#name" do
    let(:scene) { build(:broadcast_scene, name: "  Перерыв ") }

    it { expect(scene.name).to eq("Перерыв") }
  end

  describe "texts" do
    let(:scene) { build(:broadcast_scene, title: "  Перерыв ", subtitle: " \r\n ", body: "\r\nСудьи:\r\n{judges}\r\n") }

    it "drops the edge blanks and the carriage returns a browser sends" do
      expect([ scene.title, scene.subtitle, scene.body ]).to eq([ "Перерыв", nil, "Судьи:\n{judges}" ])
    end
  end

  describe "#texts_for" do
    let_it_be(:competition) { create(:competition, :series, name: "Серия 2") }

    let(:scene) { build(:broadcast_scene, title: "{competition}", subtitle: nil, body: "Этап: {stage}\n{other}") }

    it "fills the placeholders of every text" do
      expect(scene.texts_for(competition)).to eq(title: "Серия 2", subtitle: "", body: "Этап: Серия 2\n{other}")
    end

    it "leaves them empty without a competition" do
      expect(scene.texts_for(nil)).to eq(title: "", subtitle: "", body: "Этап: \n{other}")
    end
  end

  describe "#position" do
    let_it_be(:scene_set) { create(:broadcast_scene_set) }
    let_it_be(:elsewhere) { create(:broadcast_scene, position: 9) }

    context "when the set has no scenes" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set) }

      it { expect(scene.position).to eq(1) }
    end

    context "when the set already has scenes" do
      let_it_be(:first) { create(:broadcast_scene, broadcast_scene_set: scene_set, position: 4) }

      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set) }

      it { expect(scene.position).to eq(5) }
    end

    context "when it is given" do
      let(:scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, position: 2) }

      it { expect(scene.position).to eq(2) }
    end
  end

  describe "set scenes order" do
    let_it_be(:scene_set) { create(:broadcast_scene_set) }
    let_it_be(:late) { create(:broadcast_scene, broadcast_scene_set: scene_set, position: 3) }
    let_it_be(:early) { create(:broadcast_scene, broadcast_scene_set: scene_set, position: 1) }
    let_it_be(:tied) { create(:broadcast_scene, broadcast_scene_set: scene_set, position: 1) }

    it { expect(scene_set.scenes.to_a).to eq([ early, tied, late ]) }
  end

  describe "background" do
    let(:scene) { build(:broadcast_scene) }

    context "with an allowed content type" do
      before { scene.background.attach(io: StringIO.new("p"), filename: "bg.png", content_type: "image/png") }

      it { expect(scene).to be_valid }
    end

    %w[image/jpeg image/webp].each do |content_type|
      context "with #{content_type}" do
        before { scene.background.attach(io: StringIO.new("p"), filename: "bg", content_type:) }

        it { expect(scene).to be_valid }
      end
    end

    context "with a disallowed content type" do
      before { scene.background.attach(io: StringIO.new("p"), filename: "bg.gif", content_type: "image/gif") }

      it "reports the type" do
        scene.valid?
        expect(scene.errors.details[:background]).to eq([ { error: :content_type } ])
      end
    end

    context "when exactly at the size limit" do
      before do
        blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "bg.jpg", content_type: "image/jpeg")
        blob.update_columns(byte_size: described_class::MAX_BACKGROUND_SIZE)
        scene.background.attach(blob)
      end

      it { expect(scene).to be_valid }
    end

    context "when over the size limit" do
      before do
        blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "bg.jpg", content_type: "image/jpeg")
        blob.update_columns(byte_size: described_class::MAX_BACKGROUND_SIZE + 1)
        scene.background.attach(blob)
      end

      it "reports the size in whole megabytes" do
        scene.valid?
        expect(scene.errors[:background]).to eq([ I18n.t("errors.messages.file_size", count: 10) ])
      end
    end
  end
end
