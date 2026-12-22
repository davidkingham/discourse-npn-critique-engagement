# frozen_string_literal: true

# What a member can press on the custom home page. A discussion row is mostly
# words, so all of it opens the discussion, not only its title. The photos and
# the category in the row keep their own links.
describe "NPN critique engagement | pressing things on the home page" do
  fab!(:member) { Fabricate(:user, created_at: 6.months.ago) }
  fab!(:writer) { Fabricate(:user, created_at: 6.months.ago) }
  fab!(:critique_category) { Fabricate(:category, name: "Image Critiques") }
  fab!(:discussions) { Fabricate(:category, name: "Discussions") }
  fab!(:topic) do
    Fabricate(
      :topic,
      category: discussions,
      user: writer,
      title: "Which tripod works in soft sand",
      excerpt: "My tripod sinks when the tide goes out.",
      created_at: 1.hour.ago,
    )
  end
  fab!(:post) { Fabricate(:post, topic:, user: writer, created_at: 1.hour.ago) }

  before do
    SiteSetting.npn_critique_engagement_enabled = true
    SiteSetting.npn_fair_feed_enabled = true
    SiteSetting.npn_critique_category = critique_category.id.to_s
    sign_in(member)
    visit "/"
  end

  let(:row) { find(".npn-feed-lane--rows .npn-feed-row", text: topic.title) }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  it "opens the discussion from the words under its title" do
    click_at(row.find(".npn-feed-row__excerpt"))
    expect(topic_page).to have_topic_title(topic.title)
  end

  it "opens the discussion from its reply count" do
    click_at(row.find(".npn-feed-row__replies"))
    expect(topic_page).to have_topic_title(topic.title)
  end

  it "opens a member's card from their photo" do
    click_at(row.find(".npn-feed-row__posters .avatar"))
    expect(page).to have_css("#user-card .username", text: writer.username)
    expect(page).to have_current_path("/")
  end

  it "opens the category from its name" do
    click_at(row.find(".badge-category__name"))
    expect(page).to have_current_path(discussions.relative_url)
  end

  # The title's link lies over the row, so press the spot, as a mouse does,
  # not the element.
  def click_at(element)
    element.hover
    page.driver.with_playwright_page do |playwright_page|
      box = element.evaluate_script(<<~JS)
        (() => {
          const { x, y, width, height } = this.getBoundingClientRect();
          return [x + Math.min(width / 2, 20), y + height / 2];
        })()
      JS
      playwright_page.mouse.click(*box)
    end
  end
end
