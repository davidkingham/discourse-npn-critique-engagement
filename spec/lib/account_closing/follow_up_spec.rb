# frozen_string_literal: true

require_relative "../../support/account_closing_helpers"

describe DiscourseNpnCritiqueEngagement::AccountClosing::FollowUp do
  include AccountClosingHelpers

  fab!(:admin)
  fab!(:member) { Fabricate(:user, username: "Leaving_Member", refresh_auto_groups: true) }
  fab!(:critic) { Fabricate(:user, refresh_auto_groups: true) }

  before { SiteSetting.npn_critique_engagement_enabled = true }

  it "goes on with what's left, and then forgets the list" do
    photograph = image(member, "red")
    thread = start_thread(member, "Frost on the marsh grass", "secretword")
    linking = start_thread(critic, "A thread by somebody else", "See #{thread.url}")
    closure = close_account(member, admin)
    expect(closure.follow_up).to include("topic_ids" => [thread.id])
    expect(closure.follow_up["addresses"]).to include(a_string_including("frost-on-the-marsh"))
    expect(linking.reload.first_post.raw).to include(thread.id.to_s)

    # The forum was restarted before the files' turn came.
    Jobs::NpnFinishAccountClosure.jobs.clear
    Jobs::NpnFinishAccountClosures.new.execute({})
    expect(Jobs::NpnFinishAccountClosure.jobs).to be_empty
    closure.update_columns(updated_at: 20.minutes.ago)
    Jobs::NpnFinishAccountClosures.new.execute({})
    expect_job_enqueued(job: :npn_finish_account_closure, args: { closure_id: closure.id })

    Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)

    expect_job_enqueued(job: :npn_index_emptied_threads, args: { topic_ids: [thread.id] })
    expect(closure.reload).to have_attributes(state: "closed", follow_up: {})
    expect(Upload.exists?(photograph.id)).to eq(false)
  end

  it "deletes the files even when something else fails, and goes on with the rest later" do
    photograph = image(member, "red")
    start_thread(member, "Frost on the marsh grass", "secretword")
    closure = close_account(member, admin)
    Oneboxer.stubs(:invalidate).raises(StandardError.new("cache"))

    expect { Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id) }.to raise_error(
      "cache",
    )
    expect(Upload.exists?(photograph.id)).to eq(false)
    expect(closure.reload.state).to eq("closed")
    expect(closure.follow_up.keys).to contain_exactly("addresses", "post_ids")

    Oneboxer.unstub(:invalidate)
    Jobs::NpnFinishAccountClosure.jobs.clear
    closure.update_columns(updated_at: 20.minutes.ago)
    Jobs::NpnFinishAccountClosures.new.execute({})
    expect_job_enqueued(job: :npn_finish_account_closure, args: { closure_id: closure.id })
    Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)
    expect(closure.reload).to have_attributes(state: "closed", follow_up: {})
  end

  it "takes a thread's old title out of the search, also when the thread was deleted before" do
    SearchIndexer.enable
    thread = start_thread(member, "Frost on the marsh grass", "secretword")
    trashed = start_thread(member, "Marsh in the evening light", "secretword")
    replies = [thread, trashed].map { |topic| write(critic, topic, "The light is lovely.") }
    PostDestroyer.new(admin, trashed.first_post, context: "spec").destroy
    found = -> { PostSearchData.where(post_id: replies).where("search_data::text LIKE '%marsh%'") }
    expect(found.call.count).to eq(2)

    closure = close_account(member, admin)
    Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)
    Jobs::NpnIndexEmptiedThreads.new.execute(topic_ids: [thread.id, trashed.id])

    expect(found.call).to be_empty
    expect(PostSearchData.exists?(post_id: replies.first.id)).to eq(true)
    expect(Post.exists?(replies.last.id)).to eq(true)
  end

  it "does nothing for a closure that isn't final" do
    closure = closures.create!(user_id: member.id, acting_user_id: admin.id, state: "stopped")
    photograph = image(member, "red")

    Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)
    Jobs::NpnFinishAccountClosures.new.execute({})

    expect(Upload.exists?(photograph.id)).to eq(true)
    expect(closure.reload.state).to eq("stopped")
  end
end
