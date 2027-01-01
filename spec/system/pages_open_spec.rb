# frozen_string_literal: true

# Opens every page this plugin adds. A core change that breaks one leaves it
# blank or half drawn, so each check waits for something only the finished page
# shows.
describe "NPN critique engagement | every page opens" do
  fab!(:admin)
  fab!(:member) { Fabricate(:user, created_at: 6.months.ago) }
  fab!(:category) { Fabricate(:category, name: "Image Critiques") }
  fab!(:landscape_tag) { Fabricate(:tag, name: "landscape") }
  fab!(:topic) do
    Fabricate(
      :topic,
      category:,
      user: member,
      tags: [landscape_tag],
      title: "Morning fog over the ridge",
      created_at: 1.day.ago,
    )
  end
  fab!(:post) { Fabricate(:post, topic:, user: member, created_at: 1.day.ago) }

  before do
    SiteSetting.npn_critique_engagement_enabled = true
    SiteSetting.npn_critique_category = category.id.to_s
    SiteSetting.npn_year_end_categories = "landscape:Landscape:landscape:"

    DiscourseNpnCritiqueEngagement::Score.create!(
      user_id: member.id,
      score: -250,
      tier: :priority_outreach,
      created_topics: 8,
      topics_replied: 1,
      computed_at: Time.zone.now,
    )
  end

  context "for a member" do
    before { sign_in(member) }

    it "opens the leaderboard" do
      visit "/critique-engagement/leaderboard"
      expect(page).to have_css(".npn-leaderboard__title")
      expect(page).to have_css(".npn-leaderboard__hall-of-fame-link")
    end

    it "opens the hall of fame" do
      visit "/critique-engagement/hall-of-fame"
      expect(page).to have_css(".npn-hall-of-fame__title")
      expect(page).to have_css(".npn-hall-of-fame__rising")
    end

    it "opens their own critique impact page" do
      visit "/u/#{member.username}/critique-impact"
      expect(page).to have_css(".npn-impact__title")
      expect(page).to have_css(".npn-impact__stats")
    end

    it "opens the custom home page" do
      SiteSetting.npn_fair_feed_enabled = true
      visit "/"
      expect(page).to have_css(".npn-feed")
      expect(page).to have_css(".npn-feed", text: topic.title)
    end
  end

  context "for a visitor" do
    it "opens the Editors' Picks gallery and moves between years" do
      visit "/editors-picks"
      expect(page).to have_css(".npn-editors-picks-overview__label", text: "Landscape")

      expect(page).to have_title("Editors' Picks - #{SiteSetting.title}", exact: true)

      click_link "2025"
      expect(page).to have_css(".npn-editors-picks-gallery__title", text: "2025")
      expect(page).to have_css(".npn-editors-picks-winner", count: 27)

      click_link "2019"
      expect(page).to have_css(".npn-editors-picks-gallery__title", text: "2019")
      expect(page).to have_current_path("/editors-picks/2019")
      expect(page).to have_css(".npn-editors-picks-winner", count: 21)
    end
  end

  context "for staff" do
    before { sign_in(admin) }

    it "opens the moderator dashboard" do
      visit "/moderate"
      expect(page).to have_css(".npn-moderate__title")
      expect(page).to have_css(".npn-moderate__coverage-list")
    end

    it "opens Editors' Picks" do
      visit "/moderate/editors-picks"
      expect(page).to have_css(".npn-editors-picks__title")
      expect(page).to have_css(".npn-editors-picks__week-nav")
    end

    it "opens outreach and the exclusion window" do
      visit "/moderate/outreach"
      expect(page).to have_css(".npn-admin-outreach__username", text: member.username)

      find(".npn-admin-outreach__exclude").click
      expect(page).to have_css(".npn-outreach-exclusion-modal__reason")
    end

    it "opens the report" do
      visit "/moderate/report"
      expect(page).to have_css(".npn-admin-report__stats")
    end

    it "opens year-end picks and the overview" do
      visit "/moderate/year-end"
      expect(page).to have_css(".npn-year-end__title")
      expect(page).to have_css(".npn-year-end__category")

      visit "/moderate/year-end/overview"
      expect(page).to have_css(".npn-year-end-overview__category")
    end

    it "previews and publishes a year's gallery page" do
      DiscourseNpnCritiqueEngagement::YearEndPlace.create!(
        year: 2026,
        category: "landscape",
        topic: topic,
        user: admin,
        place: 1,
      )

      visit "/editors-picks/2026"
      expect(page).to have_css(".npn-editors-picks-gallery__draft")
      expect(page).to have_css(".npn-editors-picks-winner__title", text: topic.title)

      visit "/moderate/year-end/overview?year=2026"
      find(".npn-year-end-gallery-form__publish").click
      find(".dialog-footer .btn-primary").click
      expect(page).to have_no_css(".npn-year-end-gallery-form__publish")
      expect(DiscourseNpnCritiqueEngagement::YearEndGallery.published.pluck(:year)).to eq([2026])

      visit "/latest"
      find(".npn-picks-announcement__link").click
      expect(page).to have_css(".npn-editors-picks-gallery__title", text: "2026")
      expect(page).to have_no_css(".npn-picks-announcement")

      visit "/latest"
      expect(page).to have_css("#main-outlet .topic-list")
      expect(page).to have_no_css(".npn-picks-announcement")
    end

    it "opens the health tab in the plugin's admin settings" do
      visit "/admin/plugins/discourse-npn-critique-engagement/health"
      expect(page).to have_css(".npn-admin-health")
    end
  end
end
