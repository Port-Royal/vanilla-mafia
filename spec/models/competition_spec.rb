require 'rails_helper'

RSpec.describe Competition, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:parent).class_name("Competition").optional }
    it { is_expected.to have_many(:children).class_name("Competition").with_foreign_key(:parent_id).dependent(:destroy) }
    it { is_expected.to have_many(:games).dependent(:restrict_with_error) }
    it { is_expected.to have_many(:videos).class_name("CompetitionVideo").dependent(:destroy).inverse_of(:competition) }
    it { is_expected.to have_many(:news).dependent(:nullify) }
    it { is_expected.to have_many(:player_awards).dependent(:restrict_with_error) }
  end

  describe '#destroy' do
    let!(:competition) { create(:competition) }

    context 'when a news article is linked to the competition' do
      let!(:news) { create(:news, competition:) }

      it 'destroys the competition' do
        expect { competition.destroy }.to change(described_class, :count).by(-1)
      end

      it 'keeps the news article, unlinked' do
        competition.destroy
        expect(news.reload.competition_id).to be_nil
      end
    end

    context 'when an award was given in the competition' do
      let!(:player_award) { create(:player_award, competition:) }

      it 'keeps the competition' do
        expect(competition.destroy).to be(false)
      end

      it 'keeps the award' do
        competition.destroy
        expect(player_award.reload.competition_id).to eq(competition.id)
      end

      it 'explains why in Russian' do
        competition.destroy
        expect(competition.errors[:base]).to eq([ "Невозможно удалить запись, так как существуют зависимости: награды игроков" ])
      end
    end

    context 'when the competition has stages' do
      let!(:competition) { create(:competition, :season) }
      let!(:stage) { create(:competition, :series, parent: competition) }
      let!(:substage) { create(:competition, :round, parent: stage) }

      context 'when nothing depends on them' do
        it 'destroys the competition with its stages' do
          expect { competition.destroy }.to change(described_class, :count).by(-3)
        end
      end

      context 'when an award was given in a stage' do
        before { create(:player_award, competition: stage) }

        it 'keeps the competition' do
          expect(competition.destroy).to be(false)
        end

        it 'keeps the stages' do
          competition.destroy
          expect(described_class.where(id: [ stage.id, substage.id ]).count).to eq(2)
        end

        it 'names the awards as what blocks the delete' do
          competition.destroy
          expect(competition.errors[:base]).to eq([ "Невозможно удалить запись, так как во вложенных этапах есть награды игроков" ])
        end

        # Without the early refusal the stages would start being destroyed, the stage of a stage first, before the
        # stage with the award refuses and the transaction rolls it all back.
        it 'refuses before deleting anything' do
          statements = []
          record_sql = ->(*, payload) { statements << payload[:sql] }
          ActiveSupport::Notifications.subscribed(record_sql, "sql.active_record") { competition.destroy }
          expect(statements.grep(/\ADELETE/)).to be_empty
        end
      end

      context 'when a game was played in a stage of a stage' do
        before { create(:game, competition: substage) }

        it 'names the games as what blocks the delete' do
          competition.destroy
          expect(competition.errors[:base]).to eq([ "Невозможно удалить запись, так как во вложенных этапах есть игры" ])
        end
      end

      context 'when stages have both games and awards' do
        before do
          create(:game, competition: stage)
          create(:player_award, competition: substage)
        end

        it 'names both' do
          competition.destroy
          expect(competition.errors[:base])
            .to eq([ "Невозможно удалить запись, так как во вложенных этапах есть игры и награды игроков" ])
        end
      end

      context 'when the English locale is on' do
        before { create(:player_award, competition: stage) }

        it 'names the awards in English' do
          messages = I18n.with_locale(:en) do
            competition.destroy
            competition.errors[:base]
          end
          expect(messages).to eq([ "Cannot delete record because stages under it have player awards" ])
        end
      end

      context 'when only the competition itself has an award' do
        before { create(:player_award, competition:) }

        it 'gives the reason of its own restriction' do
          competition.destroy
          expect(competition.errors[:base]).to eq([ "Невозможно удалить запись, так как существуют зависимости: награды игроков" ])
        end
      end
    end
  end

  describe '#videos' do
    let_it_be(:competition) { create(:competition) }
    let_it_be(:third) { create(:competition_video, competition:, position: 3) }
    let_it_be(:first) { create(:competition_video, competition:, position: 1) }
    let_it_be(:second_earlier) { create(:competition_video, competition:, position: 2) }
    let_it_be(:second_later) { create(:competition_video, competition:, position: 2) }
    let_it_be(:elsewhere) { create(:competition_video, position: 0) }

    it 'lists the competition videos by position, then by id' do
      expect(competition.videos).to eq([ first, second_earlier, second_later, third ])
    end
  end

  describe 'validations' do
    subject { build(:competition) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to define_enum_for(:kind).with_values(Competition::KINDS).backed_by_column_of_type(:string).without_scopes }
    it 'validates uniqueness of slug' do
      create(:competition, slug: "taken")
      competition = build(:competition, slug: "taken")
      expect(competition).not_to be_valid
      expect(competition.errors[:slug]).to be_present
    end

    context 'when a sibling already has the name' do
      let_it_be(:parent) { create(:competition, :season) }
      let_it_be(:sibling) { create(:competition, :series, parent:, name: "Серия 1") }
      let(:competition) { build(:competition, :series, parent:, name: "Серия 1", slug: "another-slug") }

      it 'is invalid' do
        expect(competition).not_to be_valid
      end

      it 'reports the name as taken' do
        competition.valid?
        expect(competition.errors.details[:name]).to include(a_hash_including(error: :taken))
      end
    end

    context 'when a competition under another parent has the name' do
      let_it_be(:other_child) { create(:competition, :series, parent: create(:competition, :season), name: "Серия 1") }
      let(:competition) { build(:competition, :series, parent: create(:competition, :season), name: "Серия 1") }

      it 'is valid' do
        expect(competition).to be_valid
      end
    end

    context 'when another root competition has the name' do
      let_it_be(:other_root) { create(:competition, name: "Фанки", slug: "fun-games") }
      let(:competition) { build(:competition, name: "Фанки") }

      it 'is valid' do
        expect(competition).to be_valid
      end
    end

    context 'when name and slug are both blank' do
      subject { build(:competition, name: nil, slug: nil) }

      it 'is invalid due to blank name and slug' do
        expect(subject).not_to be_valid
        expect(subject.errors[:name]).to be_present
        expect(subject.errors[:slug]).to be_present
      end
    end
  end

  describe '.featured' do
    let_it_be(:featured) { create(:competition, :featured) }
    let_it_be(:regular) { create(:competition) }

    it 'returns only featured competitions' do
      expect(described_class.featured).to include(featured)
      expect(described_class.featured).not_to include(regular)
    end
  end

  describe '.ordered' do
    let_it_be(:second) { create(:competition, position: 2) }
    let_it_be(:first) { create(:competition, position: 1) }
    let_it_be(:no_position) { create(:competition) }

    # Competitions saved before the position was assigned on create may have none.
    before_all { no_position.update_column(:position, nil) }

    it 'orders by position ascending with nulls first, then by id' do
      expect(described_class.ordered).to eq([ no_position, first, second ])
    end
  end

  describe '#position' do
    let_it_be(:parent) { create(:competition, :season, position: 9) }
    let_it_be(:other_parent) { create(:competition, :season, position: 3) }
    let_it_be(:other_stage) { create(:competition, :series, parent: other_parent, position: 20) }

    context 'when the parent has no stages' do
      let(:competition) { create(:competition, :series, parent:) }

      it { expect(competition.position).to eq(1) }
    end

    context 'when the parent has stages' do
      let(:competition) { create(:competition, :series, parent:) }

      before do
        create(:competition, :series, parent:, position: 5)
        create(:competition, :series, parent:, position: 2)
      end

      it 'follows the highest position among them' do
        expect(competition.position).to eq(6)
      end
    end

    context 'when the competition has no parent' do
      let(:competition) { create(:competition, :season) }

      it 'follows the highest position among the root competitions' do
        expect(competition.position).to eq(10)
      end
    end

    context 'when the parent is saved together with the competition' do
      let(:competition) { create(:competition, :series, parent: build(:competition, :season)) }

      it { expect(competition.position).to eq(1) }
    end

    context 'when it is given' do
      let(:competition) { create(:competition, :series, parent:, position: 4) }

      it { expect(competition.position).to eq(4) }
    end

    context 'when an existing competition is updated' do
      let!(:competition) { create(:competition, :series, parent:, position: 2) }

      before { create(:competition, :series, parent:, position: 7) }

      it 'keeps the position' do
        expect { competition.update!(name: "Финал") }.not_to change { competition.reload.position }
      end

      it 'keeps the position under another parent' do
        expect { competition.update!(parent: other_parent) }.not_to change { competition.reload.position }
      end
    end

    context 'when a competition saved without a position is updated' do
      let!(:competition) { create(:competition, :series, parent:) }

      before { competition.update_column(:position, nil) }

      it 'leaves the position blank' do
        expect { competition.update!(name: "Финал") }.not_to change { competition.reload.position }.from(nil)
      end
    end
  end

  describe '.roots' do
    let_it_be(:root) { create(:competition) }
    let_it_be(:child) { create(:competition, :with_parent) }

    it 'returns competitions without a parent' do
      expect(described_class.roots).to include(root)
      expect(described_class.roots).not_to include(child)
    end
  end

  describe '.running' do
    let_it_be(:running) { create(:competition, ended_on: nil) }
    let_it_be(:finished) { create(:competition, ended_on: Date.new(2025, 12, 31)) }

    it 'returns competitions without an ended_on date' do
      expect(described_class.running).to include(running)
    end

    it 'excludes finished competitions' do
      expect(described_class.running).not_to include(finished)
    end
  end

  describe '#parent_is_not_self' do
    it 'is invalid when parent_id equals own id' do
      competition = create(:competition)
      competition.parent_id = competition.id
      expect(competition).not_to be_valid
      expect(competition.errors[:parent_id]).to eq([ "cannot reference itself" ])
    end

    it 'is valid when parent_id differs from own id' do
      parent = create(:competition)
      competition = create(:competition, parent: parent)
      expect(competition).to be_valid
    end
  end

  describe '#generate_slug' do
    it 'generates a slug from the name when slug is blank' do
      competition = build(:competition, name: "Season One", slug: nil)
      competition.valid?
      expect(competition.slug).to eq("season-one")
    end

    it 'does not overwrite an existing slug' do
      competition = build(:competition, name: "Season One", slug: "custom-slug")
      competition.valid?
      expect(competition.slug).to eq("custom-slug")
    end

    context 'when the competition has a parent' do
      let_it_be(:parent) { create(:competition, :season, slug: "sezon-7") }
      let(:competition) { build(:competition, :series, parent:, name: "Серия 1", slug: nil) }

      it 'prefixes the slug with the parent slug' do
        competition.valid?
        expect(competition.slug).to eq("sezon-7-seriya-1")
      end
    end
  end

  describe 'parent-child relationship' do
    let_it_be(:parent) { create(:competition, :season) }
    let_it_be(:child) { create(:competition, :series, parent: parent) }

    it 'links parent to children' do
      expect(parent.children).to include(child)
    end

    it 'links child to parent' do
      expect(child.parent).to eq(parent)
    end
  end

  describe '#to_param' do
    let_it_be(:competition) { create(:competition, slug: "season-5") }

    it 'returns the slug' do
      expect(competition.to_param).to eq("season-5")
    end
  end

  describe '#child_kind' do
    context 'when the competition is a season' do
      let(:competition) { build(:competition, :season) }

      it 'returns series' do
        expect(competition.child_kind).to eq("series")
      end
    end

    context 'when the competition is a tournament' do
      let(:competition) { build(:competition, :tournament) }

      it 'returns its own kind' do
        expect(competition.child_kind).to eq("tournament")
      end
    end
  end

  describe '#root' do
    context 'when competition has no parent' do
      let_it_be(:competition) { create(:competition, :season) }

      it 'returns itself' do
        expect(competition.root).to eq(competition)
      end
    end

    context 'when competition has a parent' do
      let_it_be(:parent) { create(:competition, :season) }
      let_it_be(:child) { create(:competition, :series, parent: parent) }

      it 'returns the root ancestor' do
        expect(child.root).to eq(parent)
      end
    end

    context 'when competition has a grandparent' do
      let_it_be(:grandparent) { create(:competition, :season) }
      let_it_be(:parent) { create(:competition, :series, parent: grandparent) }
      let_it_be(:grandchild) { create(:competition, :round, parent: parent) }

      it 'returns the root ancestor' do
        expect(grandchild.root).to eq(grandparent)
      end
    end

    context 'when parent is eager-loaded' do
      let_it_be(:parent) { create(:competition, :season) }
      let_it_be(:child) { create(:competition, :series, parent: parent) }

      it 'uses the eager-loaded parent' do
        loaded = Competition.includes(:parent).find(child.id)
        expect(loaded.association(:parent)).to be_loaded
        expect(loaded.root).to eq(parent)
      end
    end
  end

  describe 'parent loops' do
    # Examples change parents in memory, so each one gets fresh copies whatever order the suite runs in.
    let_it_be(:season, refind: true, reload: false) { create(:competition, :season) }
    let_it_be(:series, refind: true, reload: false) { create(:competition, :series, parent: season) }
    let_it_be(:round, refind: true, reload: false) { create(:competition, :round, parent: series) }

    context 'when the new parent is a child' do
      before { season.parent = series }

      it { expect(season).not_to be_valid }

      it 'names the loop' do
        season.valid?
        expect(season.errors[:parent_id]).to include(I18n.t('errors.messages.parent_loop'))
      end
    end

    context 'when the new parent is a deeper descendant' do
      before { season.parent = round }

      it { expect(season).not_to be_valid }
    end

    context 'when the parent id is set, as the admin form does' do
      before { season.parent_id = round.id }

      it { expect(season).not_to be_valid }
    end

    context 'when the new parent is in another branch' do
      let_it_be(:other_season) { create(:competition, :season) }

      before { series.parent = other_season }

      it { expect(series).to be_valid }
    end

    context 'when a new competition gets a parent' do
      let(:competition) { build(:competition, :round, parent: round) }

      it { expect(competition).to be_valid }
    end

    context 'when a competition created before the loop sits under it' do
      let_it_be(:early) { create(:competition, :round) }
      let_it_be(:looped) { create(:competition, :season) }
      let_it_be(:looped_series) { create(:competition, :series, parent: looped) }

      before_all do
        looped.update_column(:parent_id, looped_series.id)
        early.update_column(:parent_id, looped_series.id)
      end

      it 'takes its root from the loop, not from itself' do
        expect(Timeout.timeout(5) { early.reload.root }).to eq(looped)
      end
    end

    context 'when rows were already saved in a loop' do
      let_it_be(:looped) { create(:competition, :season) }
      let_it_be(:looped_series) { create(:competition, :series, parent: looped) }
      let_it_be(:looped_round) { create(:competition, :round, parent: looped_series) }

      before_all { looped.update_column(:parent_id, looped_series.id) }

      it 'gives every competition of the tree the same root, the loop member created first' do
        expect(Timeout.timeout(5) { [ looped, looped_series, looped_round ].map { |competition| competition.reload.root } })
          .to eq([ looped, looped, looped ])
      end

      it 'still lists the ancestors, each once' do
        expect(Timeout.timeout(5) { looped_round.reload.ancestors }).to eq([ looped, looped_series ])
      end

      it 'still lists the subtree, each once' do
        expect(Timeout.timeout(5) { looped.reload.subtree_ids }).to contain_exactly(looped.id, looped_series.id, looped_round.id)
      end

      it 'rejects saving the loop again' do
        expect(looped.reload).not_to be_valid
      end

      it 'lists the ancestors of a competition inside the loop without itself' do
        expect(Timeout.timeout(5) { looped.reload.ancestors }).to eq([ looped_series ])
      end

      it 'still validates a competition under the loop' do
        expect(Timeout.timeout(5) { looped_round.reload.valid? }).to be true
      end
    end
  end

  describe '#ancestors' do
    context 'when competition has no parent' do
      let_it_be(:competition) { create(:competition, :season) }

      it 'returns an empty array' do
        expect(competition.ancestors).to eq([])
      end
    end

    context 'when competition has a parent' do
      let_it_be(:parent) { create(:competition, :season) }
      let_it_be(:child) { create(:competition, :series, parent: parent) }

      it 'returns the parent in an array' do
        expect(child.ancestors).to eq([ parent ])
      end
    end

    context 'when competition has a grandparent' do
      let_it_be(:grandparent) { create(:competition, :season) }
      let_it_be(:parent) { create(:competition, :series, parent: grandparent) }
      let_it_be(:grandchild) { create(:competition, :round, parent: parent) }

      it 'returns ancestors from root to immediate parent' do
        expect(grandchild.ancestors).to eq([ grandparent, parent ])
      end
    end
  end

  describe '#season' do
    context 'when it is a season' do
      let_it_be(:season) { create(:competition, :season) }

      it 'returns itself' do
        expect(season.season).to eq(season)
      end
    end

    context 'when it is a season under another competition' do
      let_it_be(:league) { create(:competition, :tournament) }
      let_it_be(:season) { create(:competition, :season, parent: league) }

      it 'returns itself, not the root' do
        expect(season.season).to eq(season)
      end
    end

    context 'when it is a stage under a season' do
      let_it_be(:league) { create(:competition, :tournament) }
      let_it_be(:season) { create(:competition, :season, parent: league) }
      let_it_be(:series) { create(:competition, :series, parent: season) }
      let_it_be(:round) { create(:competition, :round, parent: series) }

      it 'returns the nearest season above it, not the root' do
        expect(round.season).to eq(season)
      end
    end

    context 'when no season is above it' do
      let_it_be(:tournament) { create(:competition, :tournament) }
      let_it_be(:round) { create(:competition, :round, parent: tournament) }

      it 'falls back to the root' do
        expect(round.season).to eq(tournament)
      end
    end

    context 'when it is a standalone series' do
      let_it_be(:series) { create(:competition, :series) }

      it 'returns itself' do
        expect(series.season).to eq(series)
      end
    end
  end

  describe '.seasons_by_id' do
    include SqlQueries

    let_it_be(:season) { create(:competition, :season) }
    let_it_be(:series) { create(:competition, :series, parent: season) }
    let_it_be(:round) { create(:competition, :round, parent: series) }
    let_it_be(:other_season) { create(:competition, :season) }
    let_it_be(:unasked) { create(:competition, :series, parent: other_season) }
    let_it_be(:tournament) { create(:competition, :tournament) }
    let_it_be(:tournament_round) { create(:competition, :round, parent: tournament) }
    let_it_be(:ids) { [ round.id, series.id, other_season.id, tournament_round.id ] }
    let(:seasons) { described_class.seasons_by_id(ids) }
    let(:loaded) { [] }
    let(:count_loaded) { ->(*, payload) { loaded << payload[:record_count] if payload[:class_name] == "Competition" } }

    it 'maps every id asked for to its season, or to its root when no season is above it' do
      expect(seasons).to eq(round.id => season, series.id => season, other_season.id => other_season,
                            tournament_round.id => tournament)
    end

    it 'loads the trees in one query' do
      expect(queries_during { seasons.values.map(&:started_on) }.size).to eq(1)
    end

    it 'ignores repeated, nil and unknown ids' do
      expect(described_class.seasons_by_id([ series.id, series.id, nil, unasked.id + 1000 ])).to eq(series.id => season)
    end

    it 'loads only the trees asked for' do
      ActiveSupport::Notifications.subscribed(count_loaded, "instantiation.active_record") { seasons }
      expect(loaded.sum).to eq(6)
    end

    context 'when no ids are given' do
      it 'returns an empty hash' do
        expect(described_class.seasons_by_id([])).to eq({})
      end
    end

    context 'when rows were saved in a loop' do
      let_it_be(:looped) { create(:competition, :tournament) }
      let_it_be(:looped_series) { create(:competition, :series, parent: looped) }
      let_it_be(:looped_round) { create(:competition, :round, parent: looped_series) }

      before_all { looped.update_column(:parent_id, looped_series.id) }

      it 'falls back to the same root as #root does' do
        expect(Timeout.timeout(5) { described_class.seasons_by_id([ looped_round.id, looped_series.id ]) })
          .to eq(looped_round.id => looped, looped_series.id => looped)
      end
    end
  end

  describe '#subtree_ids' do
    context 'when competition has no children' do
      let_it_be(:leaf) { create(:competition) }

      it 'returns only its own id' do
        expect(leaf.subtree_ids).to eq([ leaf.id ])
      end
    end

    context 'when competition has children' do
      let_it_be(:root) { create(:competition, :season) }
      let_it_be(:child1) { create(:competition, :series, parent: root) }
      let_it_be(:child2) { create(:competition, :series, parent: root) }

      it 'returns its own id and all children ids' do
        expect(root.subtree_ids).to contain_exactly(root.id, child1.id, child2.id)
      end
    end

    context 'when competition has nested descendants' do
      let_it_be(:root) { create(:competition, :season) }
      let_it_be(:child) { create(:competition, :series, parent: root) }
      let_it_be(:grandchild) { create(:competition, :round, parent: child) }

      it 'returns all descendant ids recursively' do
        expect(root.subtree_ids).to contain_exactly(root.id, child.id, grandchild.id)
      end
    end
  end
end
