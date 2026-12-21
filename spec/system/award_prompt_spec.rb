# frozen_string_literal: true

# The award prompt in the reply composer, end to end: a photographer
# replying to a critique of their own photo, who only wants to give the
# award. The tap saves it at once, so the reply that is still open has
# nothing in it, and pressing Reply there only gets core's "Post can't be
# empty". The prompt has to say the award is done and let them close up.
describe "NPN critique engagement | award prompt in the reply composer" do
  fab!(:photographer) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:critic) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:critique_category, :category)
  fab!(:topic) { Fabricate(:topic, user: photographer, category: critique_category) }
  fab!(:photo) { Fabricate(:post, topic:, user: photographer) }
  fab!(:critique) do
    Fabricate(
      :post,
      topic:,
      user: critic,
      raw: "The light on the ridge is lovely. I'd crop a little off the left edge.",
    )
  end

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

  def open_reply_to_critique
    visit topic.url
    find("#post_#{critique.post_number} .post-controls .reply").click
    expect(composer).to be_opened
    expect(page).to have_css(".npn-award-prompt")
  end

  def give_award
    find(".npn-award-prompt [data-award='trophy']").click
    expect(page).to have_css(".npn-award-prompt [data-award='trophy'].--given")
  end

  def award_saved?
    DiscourseReactions::ReactionUser
      .joins(:reaction)
      .where(user: photographer, post: critique)
      .where(discourse_reactions_reactions: { reaction_value: "trophy" })
      .exists?
  end

  it "saves the award on the tap and lets the photographer close the empty reply" do
    open_reply_to_critique
    expect(page).to have_no_css(".npn-award-prompt__close-reply")

    give_award

    try_until_success { expect(award_saved?).to eq(true) }
    expect(page).to have_css(
      ".npn-award-prompt__message",
      text: I18n.t("js.npn_critique_engagement.awards.prompt.given_no_reply", name: critic.name),
    )

    # The trap: Reply on the empty box.
    composer.submit
    expect(page).to have_css(".popup-tip", text: I18n.t("js.composer.error.post_missing"))

    find(".npn-award-prompt__close-reply").click

    expect(composer).to be_closed
    expect(page).to have_no_css(".dialog-body")
    expect(award_saved?).to eq(true)
    expect(topic.reload.posts_count).to eq(2)

    # Back later to write a thank-you: the award was given before this reply
    # opened, so the prompt leaves the photographer to write.
    open_reply_to_critique
    expect(page).to have_css(
      ".npn-award-prompt__message",
      text: I18n.t("js.npn_critique_engagement.awards.prompt.given", name: critic.name),
    )
    expect(page).to have_no_css(".npn-award-prompt__close-reply")
  end

  it "drops the close offer once the photographer starts writing, and posts as usual" do
    open_reply_to_critique
    give_award
    expect(page).to have_css(".npn-award-prompt__close-reply")

    composer.fill_content("Thank you, the crop is a good idea.")

    expect(page).to have_no_css(".npn-award-prompt__close-reply")

    composer.submit

    expect(composer).to be_closed
    expect(page).to have_css(".topic-post", text: "Thank you, the crop is a good idea.")
    expect(award_saved?).to eq(true)
  end

  # The prompt sits above the editor on desktop. In a reply of core's default
  # height that left a single line to type in on a laptop.
  context "with a laptop-sized window" do
    def typing_area_height
      find(".d-editor-input").native.bounding_box["height"]
    end

    def expect_prompt_takes_no_typing_room(usual_height:)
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
        open_reply_to_critique
        expect_prompt_takes_no_typing_room(usual_height: 255)
      end
    end

    it "leaves room for a member who keeps a short composer, then goes back to their height" do
      resize_window(width: 1440, height: 820) do
        visit topic.url
        page.execute_script("localStorage.setItem('discourse_composerHeight', '260px')")

        open_reply_to_critique
        expect_prompt_takes_no_typing_room(usual_height: 260)
      end
    end
  end
end
