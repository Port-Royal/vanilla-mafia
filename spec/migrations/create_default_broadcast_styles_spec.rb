# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261218120000_create_default_broadcast_styles"

RSpec.describe CreateDefaultBroadcastStyles do
  let(:migration) { described_class.new }

  describe "#up" do
    before { ActiveRecord::Migration.suppress_messages { migration.migrate(:up) } }

    it { expect(BroadcastStyle.ordered.pluck(:slug)).to eq(%w[classic gold winter]) }
    it { expect(BroadcastSetting.current.active_style.slug).to eq("winter") }
  end

  context "when the storage fails while the files are uploaded" do
    before do
      allow(ActiveStorage::Blob.service).to receive(:upload).and_raise(Errno::ENOSPC)
    end

    it "leaves no style without its files" do
      expect { ActiveRecord::Migration.suppress_messages { migration.migrate(:up) } }.to raise_error(Errno::ENOSPC)
      expect(BroadcastStyle.count).to eq(0)
    end
  end

  describe "#down" do
    before do
      ActiveRecord::Migration.suppress_messages do
        migration.migrate(:up)
        migration.migrate(:down)
      end
    end

    it "leaves the styles to the admin" do
      expect(BroadcastStyle.count).to eq(3)
    end
  end
end
