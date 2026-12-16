require "rails_helper"

RSpec.describe "Admin Competition Videos CRUD" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:competition) { create(:competition, :tournament, name: "Кубок") }
  let(:url) { "https://www.youtube.com/watch?v=#{'final' * 20}" }

  before { sign_in_as_admin(admin) }

  describe "create" do
    it "adds a video to the competition" do
      visit "/avo/resources/competition_videos/new"
      select "Кубок", from: CompetitionVideo.human_attribute_name(:competition)
      fill_in CompetitionVideo.human_attribute_name(:title), with: "Финал"
      fill_in CompetitionVideo.human_attribute_name(:url), with: url
      click_on "Сохранить"

      expect(competition.videos.map { |video| [ video.title, video.url, video.position ] }).to eq([ [ "Финал", url, 1 ] ])
    end

    it "rejects an address that is not a web link" do
      visit "/avo/resources/competition_videos/new"
      select "Кубок", from: CompetitionVideo.human_attribute_name(:competition)
      fill_in CompetitionVideo.human_attribute_name(:url), with: "javascript:alert(1)"
      click_on "Сохранить"

      expect(competition.videos).to be_empty
    end
  end

  describe "competition page" do
    let_it_be(:second) { create(:competition_video, competition:, position: 2, title: "Финал") }
    let_it_be(:first) { create(:competition_video, competition:, position: 1, title: "День 1") }
    let_it_be(:elsewhere) { create(:competition_video, title: "Чужое") }

    before { visit "/avo/resources/competitions/#{competition.slug}/videos?turbo_frame=has_many_field_show_videos" }

    it { expect(page).to have_link(first.url, href: first.url) }
    it { expect(page.text).to match(/День 1.*Финал/m) }
    it { expect(page).to have_no_content("Чужое") }
  end

  describe "index" do
    let_it_be(:video) { create(:competition_video, competition:, url: "https://www.youtube.com/watch?v=#{'final' * 20}") }

    let(:link) { find("a[href='#{video.url}']") }

    before { visit "/avo/resources/competition_videos" }

    it { expect(link[:target]).to eq("_blank") }
    it { expect(link[:rel]).to eq("noopener noreferrer") }
    it { expect(link[:title]).to eq(video.url) }
    it { expect(link.text).to eq("#{video.url.first(37)}...") }
  end

  describe "show" do
    let_it_be(:video) { create(:competition_video, competition:) }

    let(:link) { find("a[href='#{video.url}']") }

    before { visit "/avo/resources/competition_videos/#{video.id}" }

    it { expect(link.text).to eq(video.url) }
    it { expect(link[:target]).to eq("_blank") }
    it { expect(link[:rel]).to eq("noopener noreferrer") }
  end
end
