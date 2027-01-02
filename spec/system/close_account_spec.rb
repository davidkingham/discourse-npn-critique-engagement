# frozen_string_literal: true

require_relative "../support/account_closing_helpers"

describe "NPN critique engagement | closing a member's account" do
  include AccountClosingHelpers

  fab!(:admin)
  fab!(:moderator)
  fab!(:member) { Fabricate(:user, username: "leaving_member", refresh_auto_groups: true) }
  fab!(:critic) { Fabricate(:user, refresh_auto_groups: true) }

  let(:page_address) do
    "/admin/plugins/discourse-npn-critique-engagement/close-account/#{member.id}"
  end
  let!(:thread) { start_thread(member, "Frost on the marsh grass", "My photograph") }
  let!(:critique) do
    write(
      critic,
      thread,
      "[quote=\"leaving_member, post:1, topic:#{thread.id}\"]\nMy photograph\n[/quote]\n\nGood light.",
    )
  end

  before { SiteSetting.npn_critique_engagement_enabled = true }

  it "goes from the member's admin page to a closed account" do
    Jobs.run_immediately!
    sign_in(admin)
    visit "/admin/users/#{member.id}/#{member.username}"
    find(".npn-close-account-button").click

    expect(page).to have_css(".npn-close-account__going", text: "1 thread")
    expect(page).to have_css(".npn-close-account__post", text: critic.username)
    expect(page).to have_no_css(".npn-close-account__place input:checked")
    find(".npn-close-account__place input").click

    fill_in "username", with: "somebody_else"
    find(".npn-close-account__submit").click
    expect(page).to have_css(".form-kit__errors", text: "leaving_member")
    expect(User.exists?(member.id)).to eq(true)

    fill_in "username", with: "leaving_member"
    find(".npn-close-account__submit").click
    expect(page).to have_css(".npn-close-account__done", text: "1 thread emptied")

    expect(User.exists?(member.id)).to eq(false)
    expect(critique.reload.raw).to eq("Good light.")

    visit page_address
    expect(page).to have_css(".npn-close-account__done", text: admin.username)
  end

  it "ticks what is the member's in one press, and other people's pictures one by one" do
    own = image(critic, "green")
    write(critic, thread, "My own frost:\n\n![a|1x1](#{own.short_url})").tap { show(own, _1) }
    sign_in(admin)
    visit page_address

    find(".npn-close-account__tick-all").click

    quote, picture = all(".npn-close-account__place input", count: 2).to_a
    expect(quote).to be_checked
    expect(picture).not_to be_checked

    picture.click
    expect(picture).to be_checked
    expect(page).to have_css(".npn-close-account__tick-actions", text: "2 ticked")
  end

  it "leaves out places that may have something of somebody else's in them" do
    theirs = image(member, "blue")
    own = image(critic, "green")
    show(theirs, thread.first_post)
    about = "leaving_member, post:1, topic:#{thread.id}"
    words = write(critic, thread, "[quote=\"#{about}\"]\nMy photograph\n\nGood light.\n[/quote]")
    picture =
      write(
        critic,
        thread,
        "[quote=\"#{about}\"]\nMy photograph\n\n![a|1x1](#{own.short_url})\n[/quote]",
      )
    linked = write(critic, thread, "[![a|1x1](#{own.short_url})](#{theirs.short_url})")
    plain = write(critic, thread, "Again:\n\n![a|1x1](#{theirs.short_url})")
    show(own, picture)
    show([own, theirs], linked)
    show(theirs, plain)
    sign_in(admin)
    visit page_address

    find(".npn-close-account__tick-all").click

    expect(page).to have_css(".npn-close-account__tick-actions", text: "2 ticked")
    shown = all(".npn-close-account__post", count: 5).to_a
    expect(shown.map { |post| post.find("input").checked? }).to eq(
      [true, false, false, false, true],
    )
    expect(shown.map { |post| post.has_css?(".npn-close-account__warning", wait: 0) }).to eq(
      [false, true, true, true, false],
    )
    expect(shown.map { |post| post.all("img", wait: 0).size }).to eq([0, 0, 1, 2, 1])
    expect(shown[1]).to have_link("Open the post", href: words.full_url)

    shown[1].find("input").click
    expect(page).to have_css(".npn-close-account__tick-actions", text: "3 ticked")
  end

  it "lists the member's videos apart from those that somebody has to look at" do
    store = "discourse-npn-vimeo-upload"
    PluginStore.set(store, "video:41", { "user_id" => member.id })
    PluginStore.set(store, "video:42", { "user_id" => critic.id })
    sign_in(admin)
    visit page_address
    expect(page).to have_css(".npn-close-account__by-hand")
    expect(page).to have_no_css(".npn-close-account__videos, .npn-close-account__unsure-videos")

    (41..43).each { |number| write(member, thread, "https://vimeo.com/#{number}") }
    visit page_address

    videos = find(".npn-close-account__videos")
    expect(videos).to have_text("Delete these videos where they are stored:")
    expect(videos.all("a").map { |link| link["href"] }).to eq(["https://vimeo.com/41"])
    unsure = find(".npn-close-account__unsure-videos")
    expect(unsure).to have_css(".npn-close-account__warning", text: "Look at each of these")
    expect(unsure.all("a").map { |link| link["href"] }).to eq(["https://vimeo.com/43"])
  end

  it "has no note about a photograph that goes with its quote" do
    theirs = image(member, "blue")
    about = "leaving_member, post:1, topic:#{thread.id}"
    picture = "![a|1x1](#{theirs.short_url})"
    thread.first_post.revise(member, { raw: "My photograph\n\n#{picture}" })
    critique.revise(critic, { raw: "[quote=\"#{about}\"]\n#{picture}\n[/quote]\n\nGood light." })
    show(theirs, critique)
    sign_in(admin)
    visit page_address

    find(".npn-close-account__tick-all").click

    expect(page).to have_css(".npn-close-account__place input:checked", count: 1)
    expect(page).to have_css(".npn-close-account__image")
    expect(page).to have_no_css(".npn-close-account__post .npn-close-account__warning")
  end

  it "has nothing to tick in one press when there are only other people's pictures" do
    critique.revise(critic, { raw: "Good light." })
    critique.revisions.destroy_all
    own = image(critic, "green")
    write(critic, thread, "My own frost:\n\n![a|1x1](#{own.short_url})").tap { show(own, _1) }
    sign_in(admin)
    visit page_address

    expect(page).to have_css(".npn-close-account__place", count: 1)
    expect(page).to have_css(".npn-close-account__tick-all[disabled]")
  end

  it "shows posts that other people wrote in, and what a big account holds up" do
    thread.first_post.revise(critic, { raw: "My photograph, and what I know of the place" })
    counts = DiscourseNpnCritiqueEngagement::AccountClosing::Inventory.new(member).counts
    DiscourseNpnCritiqueEngagement::AccountClosing::Inventory
      .any_instance
      .stubs(:counts)
      .returns(counts.merge(replies: 999))
    sign_in(admin)
    visit page_address

    expect(page).to have_css(".npn-close-account__shared", text: "Other people edited 1")
    find("summary", text: "Show these posts").click
    expect(page).to have_link(thread.title, href: thread.first_post.url)
    expect(page).to have_css(".npn-close-account__confirm", text: "uploads anywhere on the forum")
  end

  it "says why nothing was changed, and offers to look again" do
    sign_in(admin)
    visit page_address
    fill_in "username", with: "leaving_member"
    find(".npn-close-account__submit").click
    expect(page).to have_css(".npn-close-account__running")

    write(member, thread, "One more thing")
    closure = closures.find_by(user_id: member.id)
    Jobs::NpnCloseAccount.new.execute(closure_id: closure.id, attempt: closure.attempt)

    expect(page).to have_css(".npn-close-account__stopped", text: "Nothing was changed.")
    find(".npn-close-account__look-again").click
    expect(page).to have_css(".npn-close-account__going", text: "1 critique or reply")
  end

  it "has no button for staff accounts, and none for moderators" do
    sign_in(admin)
    visit "/admin/users/#{moderator.id}/#{moderator.username}"
    expect(page).to have_css(".admin-user .username")
    expect(page).to have_no_css(".npn-close-account-button")

    sign_in(moderator)
    visit "/admin/users/#{member.id}/#{member.username}"
    expect(page).to have_css(".admin-user .username")
    expect(page).to have_no_css(".npn-close-account-button")
  end
end
