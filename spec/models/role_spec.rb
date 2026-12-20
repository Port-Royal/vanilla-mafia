require 'rails_helper'

RSpec.describe Role, type: :model do
  describe 'associations' do
    it do
      expect(subject).to have_many(:game_participations).with_foreign_key(:role_code).with_primary_key(:code)
        .dependent(:restrict_with_error)
    end

    it do
      expect(subject).to have_many(:breakdown_seats).with_foreign_key(:role_code).with_primary_key(:code)
        .dependent(:restrict_with_error)
    end
  end

  describe '#destroy' do
    let!(:role) { create(:role) }

    context 'when a game participation has the role' do
      let!(:participation) { create(:game_participation, role:) }

      it 'keeps the role' do
        expect(role.destroy).to be(false)
      end

      it 'explains why in Russian' do
        role.destroy
        expect(role.errors[:base]).to eq([ "Невозможно удалить запись, так как существуют зависимости: участия в играх" ])
      end
    end

    context 'when a breakdown seat has the role' do
      # A breakdown makes its seats when it is created, so the role goes on one of them.
      before { create(:game_breakdown).seats.first.update!(role:) }

      it 'keeps the role' do
        expect(role.destroy).to be(false)
      end

      it 'explains why in Russian' do
        role.destroy
        expect(role.errors[:base]).to eq([ "Невозможно удалить запись, так как существуют зависимости: места в разборах" ])
      end
    end

    context 'when nothing has the role' do
      it 'destroys the role' do
        expect { role.destroy }.to change(described_class, :count).by(-1)
      end
    end
  end

  describe 'validations' do
    subject { build(:role) }

    it { is_expected.to validate_presence_of(:code) }
    it { is_expected.to validate_uniqueness_of(:code) }
    it { is_expected.to validate_presence_of(:name) }
  end
end
