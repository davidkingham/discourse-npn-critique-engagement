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
