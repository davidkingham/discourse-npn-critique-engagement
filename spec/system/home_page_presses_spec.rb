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
    press_on(row.find(".npn-feed-row__excerpt"))
    expect(topic_page).to have_topic_title(topic.title)
  end

  it "opens the discussion from its reply count" do
    press_on(row.find(".npn-feed-row__replies"))
    expect(topic_page).to have_topic_title(topic.title)
  end

  it "opens a member's card from their photo" do
    row.find(".npn-feed-row__posters .avatar").click
    expect(page).to have_css("#user-card .username", text: writer.username)
    expect(page).to have_current_path("/")
  end

  it "opens the category from its name" do
    row.find(".badge-category__name").click
    expect(page).to have_current_path(discussions.relative_url)
  end

  # The title's link lies over the row's words, so press the spot where the
  # words are, as a mouse does. Clicking the element itself would be refused.
  def press_on(element)
    x, y = element.evaluate_script(<<~JS)
      (() => {
        const words = this.getBoundingClientRect();
        const row = this.closest(".npn-feed-row").getBoundingClientRect();
        return [words.left - row.left + 10, words.top - row.top + words.height / 2];
      })()
    JS
    row.click(x: x.round, y: y.round)
  end
end
