# frozen_string_literal: true

# On desktop the award prompt sits above the editor, inside the reply
# composer. In a reply of core's default height that left a single line to
# type in on a laptop, so the reply opens taller while the prompt shows.
describe "NPN critique engagement | typing room under the award prompt" do
  fab!(:photographer) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:critique_category, :category)
  fab!(:topic) { Fabricate(:topic, user: photographer, category: critique_category) }
  fab!(:photo) { Fabricate(:post, topic:, user: photographer) }
  fab!(:critique) { Fabricate(:post, topic:) }

  let(:composer) { PageObjects::Components::Composer.new }

  before do
    SiteSetting.discourse_reactions_enabled = true
    SiteSetting.discourse_reactions_enabled_reactions = "heart|trophy"
    SiteSetting.npn_critique_engagement_enabled = true
    SiteSetting.npn_critique_award_prompt_enabled = true
    SiteSetting.npn_critique_category = critique_category.id.to_s
    SiteSetting.npn_critique_award_reactions = "trophy"
    SiteSetting.npn_critique_award_menu = "trophy:Valuable critique"
    sign_in(photographer)
  end

  def typing_area_height
    find(".d-editor-input").native.bounding_box["height"]
  end

  def expect_prompt_takes_no_typing_room(usual_height:)
    find("#post_#{critique.post_number} .post-controls .reply").click
    expect(composer).to be_opened
    expect(page).to have_css(".npn-award-prompt")

    room_with_prompt = nil
    try_until_success do
      room_with_prompt = typing_area_height
      expect(room_with_prompt).to be >= 80
    end

    find(".npn-award-prompt__dismiss").click
    expect(page).to have_no_css(".npn-award-prompt")
    expect(composer).to have_settled_height(usual_height)
    # Within half a line of what the reply has without the prompt.
    expect(typing_area_height).to be <= room_with_prompt + 10
  end

  it "opens the reply taller while the prompt shows" do
    resize_window(width: 1440, height: 820) do
      visit topic.url
      expect_prompt_takes_no_typing_room(usual_height: 255)
    end
  end

  it "leaves room for a member who keeps a short composer, then goes back to their height" do
    resize_window(width: 1440, height: 820) do
      visit topic.url
      page.execute_script("localStorage.setItem('discourse_composerHeight', '260px')")
      expect_prompt_takes_no_typing_room(usual_height: 260)
    end
  end
end
