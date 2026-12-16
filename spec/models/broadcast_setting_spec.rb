require "rails_helper"

RSpec.describe BroadcastSetting do
  def image(name, body = Rails.root.join("spec/fixtures/files/broadcast/qr.png").binread)
    { io: StringIO.new(body), filename: name }
  end

  describe "associations" do
    it { is_expected.to belong_to(:active_style).class_name("BroadcastStyle").optional }
    it { is_expected.to belong_to(:competition).optional }
  end

  describe ".current" do
    context "when the settings are saved" do
      let_it_be(:settings) { create(:broadcast_setting, club_name: "ЧиМафия") }

      it { expect(described_class.current).to eq(settings) }
    end

    context "when nothing is saved yet" do
      it { expect(described_class.current).to be_new_record }
      it { expect { described_class.current }.not_to change(described_class, :count) }
    end
  end

  describe ".instance" do
    context "when nothing is saved yet" do
      let!(:settings) { described_class.instance }

      it { expect(settings).to be_persisted }
      it { expect(described_class.sole).to eq(settings) }
    end

    context "when the settings are saved" do
      let_it_be(:saved) { create(:broadcast_setting, club_name: "ЧиМафия") }

      it { expect(described_class.instance).to eq(saved) }
      it { expect { described_class.instance }.not_to change(described_class, :count) }
    end
  end

  # Two admins saving the first settings at once must not leave two rows: the database keeps the one.
  describe "a second row" do
    let_it_be(:settings) { create(:broadcast_setting) }

    it { expect { create(:broadcast_setting) }.to raise_error(ActiveRecord::RecordNotUnique) }
    it { expect { described_class.insert!({}) }.to raise_error(ActiveRecord::RecordNotUnique) }

    it "cannot slip in marked as not the one" do
      expect { described_class.insert!({ singleton: false }) }.to raise_error(ActiveRecord::StatementInvalid, /CHECK constraint failed/)
    end

    it { expect(settings.update(club_name: "ЧиМафия")).to be(true) }
  end

  describe "#style" do
    let_it_be(:fallback) { create(:broadcast_style, :fallback) }
    let_it_be(:winter) { create(:broadcast_style) }

    context "when a style is chosen" do
      let(:settings) { build(:broadcast_setting, active_style: winter) }

      it { expect(settings.style).to eq(winter) }
    end

    context "when none is" do
      let(:settings) { build(:broadcast_setting) }

      it { expect(settings.style).to eq(fallback) }
    end
  end

  describe "images" do
    let(:settings) { build(:broadcast_setting) }

    before do
      settings.public_send(attachment).attach(file)
      settings.validate
    end

    %i[logo telegram_qr].each do |name|
      context "when the #{name} is a PNG" do
        let(:attachment) { name }
        let(:file) { image("#{name}.png") }

        it { expect(settings.errors[name]).to be_empty }
      end

      context "when the #{name} is not an image" do
        let(:attachment) { name }
        let(:file) { image("#{name}.png", "<html><body>x</body></html>") }

        it { expect(settings.errors[name]).to eq([ I18n.t("errors.messages.content_type") ]) }
      end

      context "when the #{name} is too large" do
        let(:attachment) { name }
        let(:file) { image("#{name}.png", Rails.root.join("spec/fixtures/files/broadcast/qr.png").binread + ("\0" * described_class::MAX_IMAGE_SIZE)) }

        it { expect(settings.errors[name]).to eq([ I18n.t("errors.messages.file_size", count: described_class::MAX_IMAGE_SIZE / 1.megabyte) ]) }
      end
    end
  end

  describe "the image types" do
    let(:settings) { build(:broadcast_setting) }

    %w[image/png image/jpeg image/webp image/svg+xml].each do |content_type|
      context "with a logo of #{content_type}" do
        before do
          settings.logo.attach(io: StringIO.new("x"), filename: "logo", content_type:, identify: false)
          settings.validate
        end

        it { expect(settings.errors[:logo]).to be_empty }
      end
    end

    context "with an image just at the size limit" do
      before do
        settings.logo.attach(io: StringIO.new("x" * described_class::MAX_IMAGE_SIZE), filename: "logo.png", content_type: "image/png", identify: false)
        settings.validate
      end

      it { expect(settings.errors[:logo]).to be_empty }
    end

    context "when both images are wrong" do
      before do
        %i[logo telegram_qr].each { |name| settings.public_send(name).attach(io: StringIO.new("x"), filename: "a.txt", content_type: "text/plain", identify: false) }
        settings.validate
      end

      it { expect(settings.errors.attribute_names).to eq(%i[logo telegram_qr]) }
    end

    it { expect(described_class::MAX_IMAGE_SIZE).to eq(5.megabytes) }
  end

  describe "a new image uploaded with its removal ticked" do
    let(:settings) { create(:broadcast_setting) }

    before do
      settings.logo.attach(image("old.png"))
      settings.update!(logo: image("new.png"), remove_logo: "1")
      settings.reload
    end

    it { expect(settings.logo.filename.to_s).to eq("new.png") }
  end

  describe "a new logo uploaded while the telegram code is removed" do
    let(:settings) { create(:broadcast_setting) }

    before do
      settings.telegram_qr.attach(image("qr.png"))
      settings.update!(logo: image("new.png"), remove_telegram_qr: "1")
      settings.reload
    end

    it { expect([ settings.logo.attached?, settings.telegram_qr.attached? ]).to eq([ true, false ]) }
  end

  describe "removing an image" do
    let(:settings) { create(:broadcast_setting) }

    before do
      settings.logo.attach(image("logo.png"))
      settings.telegram_qr.attach(image("qr.png"))
      settings.update!(remove_logo: "1", remove_telegram_qr: "0")
      settings.reload
    end

    it { expect([ settings.logo.attached?, settings.telegram_qr.attached? ]).to eq([ false, true ]) }
  end

  describe "removing the telegram code" do
    let(:settings) { create(:broadcast_setting) }

    before do
      settings.telegram_qr.attach(image("qr.png"))
      settings.update!(remove_telegram_qr: "1")
      settings.reload
    end

    it { expect(settings.telegram_qr).not_to be_attached }
  end
end
