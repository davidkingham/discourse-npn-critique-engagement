# frozen_string_literal: true

require_relative "../../support/account_closing_helpers"

describe DiscourseNpnCritiqueEngagement::AccountClosing::Closer do
  include AccountClosingHelpers

  fab!(:admin)
  fab!(:moderator)
  fab!(:member) { Fabricate(:user, username: "Leaving_Member", refresh_auto_groups: true) }
  fab!(:critic) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:other) { Fabricate(:user, refresh_auto_groups: true) }

  let(:removed) { "Removed at the member’s request." }

  before { SiteSetting.npn_critique_engagement_enabled = true }

  # Everybody's posts except the member's own and the ones named here.
  def everyone_elses(except: [])
    snapshot(except: Post.with_deleted.where(user_id: member.id).pluck(:id) + except)
  end

  def quote(topic, text = "secretword", post_number: 1)
    "[quote=\"Leaving_Member, post:#{post_number}, topic:#{topic.id}\"]\n#{text}\n[/quote]"
  end

  describe "a member with threads, replies and conversations" do
    it "takes the member's words and leaves everyone else's" do
      thread = start_thread(member, "Frost on the marsh grass", "My secretword photograph")
      critique = write(critic, thread, "The light on the left is lovely.")
      answer = write(member, thread, "Thank you, secretword", reply_to_post_number: 2)
      second = write(other, thread, "I agree with the first critique.", reply_to_post_number: 3)
      elsewhere = start_thread(critic, "A thread by somebody else", "My own photograph")
      reply = write(member, elsewhere, "A secretword critique by the member")
      started = start_conversation(member, "A question for you", "secretword question", to: critic)
      write(critic, started, "An answer to it")
      received = start_conversation(critic, "Hello to you there", "Welcome!", to: [member, other])
      own = write(member, received, "secretword hello")
      theirs = write(other, received, "Hello from me")

      mine = Post.where(user_id: member.id).pluck(:id) + Post.where(topic_id: started.id).pluck(:id)
      before = snapshot(except: mine)
      notifications = Notification.count
      bumped = Topic.where(id: [thread.id, elsewhere.id, received.id]).pluck(:id, :bumped_at)

      closure = nil
      expect_not_enqueued_with(job: :user_email) { closure = close_account(member, admin) }

      expect(closure.reason).to eq(nil)
      expect(closure.state).to eq("files")
      expect(snapshot(except: mine)).to eq(before)
      expect(User.exists?(member.id)).to eq(false)
      expect(Topic.with_deleted.exists?(started.id)).to eq(false)
      expect(Post.with_deleted.where(id: [answer.id, reply.id, own.id])).to be_empty
      expect(Post.with_deleted.where("raw ILIKE '%secretword%'")).to be_empty

      thread.reload
      expect(thread.user_id).to eq(Discourse::SYSTEM_USER_ID)
      expect(thread.title).to eq("Removed at the member’s request (#{thread.id})")
      expect(thread.first_post.raw).to eq(removed)
      expect(thread.first_post.user_id).to eq(Discourse::SYSTEM_USER_ID)
      expect(thread.posts.pluck(:id)).to include(critique.id, second.id)
      expect(received.reload.posts.pluck(:id)).to include(theirs.id)
      expect(Topic.where(id: bumped.map(&:first)).pluck(:id, :bumped_at)).to match_array(bumped)
      expect(Notification.count).to be <= notifications
    end

    it "keeps only that the account was closed, when and by whom" do
      member.update!(name: "Secret Name")
      email = member.email
      closure = close_account(member, admin)
      Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)
      closure.reload

      log = UserHistory.where(custom_type: "npn_account_closed").sole
      expect(log.acting_user_id).to eq(admin.id)
      expect(log.details).to eq("account_number: #{member.id}")

      kept = UserHistory.all.map(&:attributes).to_json + closure.attributes.to_json
      ["Leaving_Member", "leaving_member", "Secret Name", email].each do |word|
        expect(kept).not_to include(word)
      end
      expect(closure).to have_attributes(acting_user_id: admin.id, digest: nil, chosen: [])
      expect(closure.closed_at).to be_present
    end

    it "works for somebody with nothing but an account" do
      expect(close_account(member, admin).state).to eq("files")
      expect(User.exists?(member.id)).to eq(false)
    end

    it "needs no site setting for permanent deletion" do
      SiteSetting.can_permanently_delete = false
      thread = start_thread(critic, "A thread by somebody else", "My own photograph")
      reply = write(member, thread, "A critique by the member")

      close_account(member, admin)

      expect(Post.with_deleted.exists?(reply.id)).to eq(false)
      expect(SiteSetting.can_permanently_delete).to eq(false)
    end
  end

  describe "threads" do
    it "takes out earlier versions, links, fields and the poll" do
      SiteSetting.editing_grace_period = 0
      thread =
        start_thread(
          member,
          "Dunes in the morning light",
          "secretword https://example.com/secret\n\n[poll]\n* a\n* b\n[/poll]",
        )
      post = thread.first_post
      post.revise(member, { raw: "#{post.raw}\n\nsecretword again", title: "Dunes at secretword" })
      thread.custom_fields["npn_intent"] = "secretword"
      thread.custom_fields["npn_critique_style"] = "standard"
      thread.save_custom_fields
      write(critic, thread, "The leading line works well.")
      expect(post.reload.revisions.count).to eq(1)

      expect(close_account(member, admin).state).to eq("files")

      expect(PostRevision.where(post_id: post.id)).to be_empty
      expect(TopicLink.where(post_id: post.id)).to be_empty
      expect(Poll.where(post_id: post.id)).to be_empty
      expect(TopicCustomField.where(topic_id: thread.id).pluck(:name)).to eq(%w[npn_critique_style])
      expect(post.reload).to have_attributes(raw: removed, version: 1, last_editor_id: -1)
      expect(post.cooked).to eq("<p>Removed at the member’s request.</p>")
    end

    it "empties deleted threads too, and keeps them deleted" do
      thread = start_thread(member, "Frost on the marsh grass", "secretword")
      critique = write(critic, thread, "The light on the left is lovely.")
      PostDestroyer.new(moderator, thread.first_post, context: "old").destroy

      expect(close_account(member, admin).state).to eq("files")

      thread = Topic.with_deleted.find(thread.id)
      expect(thread).to be_trashed
      expect(thread.title).not_to include("Frost")
      expect(Post.with_deleted.find_by(topic_id: thread.id, post_number: 1).raw).to eq(removed)
      expect(Post.with_deleted.exists?(critique.id)).to eq(true)
    end

    it "keeps a closed thread closed, and its category and tags" do
      category = Fabricate(:category)
      tag = Fabricate(:tag)
      thread = start_thread(member, "Frost on the marsh grass", "secretword", category: category.id)
      thread.tags << tag
      thread.update_status("closed", true, moderator)

      expect(close_account(member, admin).state).to eq("files")

      expect(thread.reload).to have_attributes(closed: true, category_id: category.id)
      expect(thread.tags).to eq([tag])
    end

    it "gives a category's own description to the system account with its text" do
      category = Fabricate(:category_with_definition, user: member)
      raw = category.topic.first_post.raw

      expect(close_account(member, admin).state).to eq("files")

      expect(category.topic.reload.user_id).to eq(Discourse::SYSTEM_USER_ID)
      expect(category.topic.first_post.raw).to eq(raw)
    end

    it "gives back a thread that is the member's by name only" do
      thread = start_thread(critic, "A thread by somebody else", "My own photograph")
      thread.update_columns(user_id: member.id)

      expect(close_account(member, admin).state).to eq("files")

      expect(thread.reload.user_id).to eq(critic.id)
      expect(thread.first_post.raw).to eq("My own photograph")
    end

    it "lets Discourse and its members go on with the thread" do
      thread = start_thread(member, "Frost on the marsh grass", "secretword")
      write(critic, thread, "The light on the left is lovely.")
      close_account(member, admin)

      answer = write(other, thread.reload, "I agree with this critique.", reply_to_post_number: 2)

      expect(thread.reload.highest_post_number).to eq(answer.post_number)
      expect(Notification.where(user_id: Discourse::SYSTEM_USER_ID)).to be_empty
    end
  end

  describe "conversations" do
    it "keeps critiques when a public thread was turned into a conversation" do
      thread = start_thread(member, "Frost on the marsh grass", "secretword")
      critique = write(critic, thread, "The light on the left is lovely.")
      TopicConverter.new(thread, admin).convert_to_private_message

      expect(close_account(member, admin).state).to eq("files")

      expect(Post.find(critique.id).raw).to eq("The light on the left is lovely.")
      expect(thread.reload.first_post.raw).to eq(removed)
    end

    it "keeps critiques when staff did that from a list of threads, without a note" do
      thread = start_thread(member, "Frost on the marsh grass", "secretword")
      critique = write(critic, thread, "The light on the left is lovely.")
      TopicsBulkAction.new(admin, [thread.id], { type: "convert_to_private_message" }).perform!
      expect(thread.reload).to have_attributes(
        user_id: member.id,
        archetype: Archetype.private_message,
      )
      expect(thread.posts.where.not(action_code: nil)).to be_empty
      expect(preview_of(member)[:counts]).to include(conversations: 0, threads: 1)

      expect(close_account(member, admin).state).to eq("files")

      expect(Post.find(critique.id).raw).to eq("The light on the left is lovely.")
      expect(thread.reload.first_post.raw).to eq(removed)
    end

    it "keeps critiques when a conversation was public in between" do
      topic = start_conversation(member, "A question for you", "secretword", to: critic)
      category = Fabricate(:category)
      TopicConverter.new(topic, admin, silent: true).convert_to_public_topic(category.id)
      critique = write(other, topic.reload, "The light on the left is lovely.")
      TopicConverter.new(topic, admin, silent: true).convert_to_private_message

      expect(close_account(member, admin).state).to eq("files")

      expect(Post.find(critique.id).raw).to eq("The light on the left is lovely.")
    end

    it "keeps others' posts in a conversation that Discourse says nothing about" do
      topic = start_conversation(member, "A question for you", "secretword", to: critic)
      answer = write(critic, topic, "The light on the left is lovely.")
      topic.update_columns(subtype: nil)
      preview = preview_of(member)
      expect(preview[:conversations]).to be_empty
      expect(preview[:doubtful_conversations].sole).to include(id: topic.id, others_messages: 1)

      expect(close_account(member, admin).state).to eq("files")

      expect(Post.find(answer.id).raw).to eq("The light on the left is lovely.")
    end

    it "keeps others' posts that staff moved into a conversation of the member's" do
      thread = start_thread(critic, "A thread by somebody else", "My own photograph")
      reply = write(member, thread, "secretword")
      critique = write(other, thread, "The light on the left is lovely.")
      moved =
        PostMover.new(thread, admin, [reply.id, critique.id], move_to_pm: true).to_new_topic(
          "Moved by the staff here",
        )
      expect(moved).to have_attributes(user_id: member.id, archetype: Archetype.private_message)

      expect(close_account(member, admin).state).to eq("files")

      kept = Post.find_by(topic_id: moved.id, user_id: other.id)
      expect(kept.raw).to eq("The light on the left is lovely.")
    end

    it "keeps others' messages in a conversation that staff gave to the member" do
      topic = start_conversation(critic, "Hello to you there", "Welcome!", to: other)
      answer = write(other, topic, "Hello from me")
      second = write(critic, topic, "Nice to meet you")
      give(topic.first_post, member)
      expect(topic.reload.user_id).to eq(member.id)
      preview = preview_of(member)
      expect(preview[:conversations]).to be_empty
      expect(preview[:doubtful_conversations].sole).to include(id: topic.id, others_messages: 2)

      expect(close_account(member, admin).state).to eq("files")

      expect(Post.find(answer.id).raw).to eq("Hello from me")
      expect(Post.find(second.id).raw).to eq("Nice to meet you")
      expect(topic.reload.first_post.raw).to eq(removed)
    end

    it "deletes one that came with a merged account" do
      topic = start_conversation(critic, "Hello to you there", "Welcome!", to: other)
      write(other, topic, "Hello from me")
      UserMerger.new(critic, member, admin).merge!
      expect(topic.reload.user_id).to eq(member.id)

      expect(close_account(member, admin).state).to eq("files")

      expect(Topic.with_deleted.exists?(topic.id)).to eq(false)
    end

    it "deletes one that the member started and staff gave back to them" do
      topic = start_conversation(member, "A question for you", "secretword user_id: 5", to: other)
      write(other, topic, "An answer to it")
      give(topic.first_post, critic)
      give(topic.first_post, member)

      expect(close_account(member, admin).state).to eq("files")

      expect(Topic.with_deleted.exists?(topic.id)).to eq(false)
    end

    it "deletes what the forum itself sent, but not what somebody else can see" do
      alone = SystemMessage.create_from_system_user(member, :welcome_user).topic
      shared =
        start_conversation(
          Discourse.system_user,
          "From the forum to you",
          "Hello",
          to: [member, critic],
        )

      expect(close_account(member, admin).state).to eq("files")

      expect(Topic.with_deleted.exists?(alone.id)).to eq(false)
      expect(shared.reload.first_post.raw).to eq("Hello")
    end
  end

  describe "what's around the posts" do
    it "deletes photographs in drafts and in the critique workspace" do
      unsent = image(member, "red")
      Draft.set(member, Draft::NEW_TOPIC, 0, { reply: "![](#{unsent.short_url})" }.to_json)
      expect(UploadReference.exists?(upload: unsent, target_type: "Draft")).to eq(true)
      mine = "draft:user:#{member.id}:topic:5"
      theirs = "draft:user:#{member.id}5:topic:5"
      PluginStore.set("discourse-npn-critique-reply", mine, { "raw" => "secretword" })
      PluginStore.set("discourse-npn-critique-reply", theirs, { "raw" => "Somebody else's" })

      closure = close_account(member, admin)
      Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)

      expect(closure.reload.result).to include("files_deleted" => 1, "files_kept" => 0)
      expect(Upload.exists?(unsent.id)).to eq(false)
      expect(PluginStore.get("discourse-npn-critique-reply", mine)).to eq(nil)
      expect(PluginStore.get("discourse-npn-critique-reply", theirs)).to be_present
    end

    it "deletes an archive that an administrator asked for, with its message" do
      start_thread(member, "Frost on the marsh grass", "secretword")
      archive = image(admin, "blue")
      export = UserExport.create!(user_id: member.id, file_name: "leaving_member")
      export.update!(upload_id: archive.id)
      message =
        SystemMessage.create_from_system_user(
          admin,
          :csv_export_succeeded,
          download_link: "[archive](#{archive.short_url})",
          export_title: "Archive",
        )
      export.update_columns(topic_id: message.topic_id)
      UploadReference.ensure_exist!(upload_ids: [archive.id], target: message)

      closure = close_account(member, admin)
      expect(closure.state).to eq("files")
      Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)

      expect(Topic.with_deleted.exists?(message.topic_id)).to eq(false)
      expect(Upload.exists?(archive.id)).to eq(false)
    end

    it "keeps what somebody decided when they were a moderator" do
      member.grant_moderation!
      StaffActionLogger.new(member).log_user_suspend(critic, "Spam in three threads", details: "")
      StaffActionLogger.new(member).log_site_setting_change("title", "Old", "New")
      member.revoke_moderation!

      close_account(member, admin)

      logs = UserHistory.where(acting_user_id: member.id)
      expect(logs.find_by(action: UserHistory.actions[:suspend_user]).details).to include(
        "Spam in three threads",
      )
      expect(logs.find_by(subject: "title")).to have_attributes(
        previous_value: "Old",
        new_value: "New",
      )
      expect(UserHistory.all.map(&:attributes).to_json.downcase).not_to include("leaving_member")
    end

    it "takes the name and the thread's title out of the staff log" do
      thread = start_thread(member, "Frost on the marsh grass", "secretword")
      unwanted = write(critic, thread, "Something that staff deleted")
      PostDestroyer.new(moderator, unwanted, context: "off topic").destroy
      StaffActionLogger.new(admin).log_site_setting_change("title", "leaving_member", "x")
      expect(UserHistory.where("details LIKE '%Frost on the marsh%'")).to exist

      close_account(member, admin)

      log = UserHistory.find_by(post_id: unwanted.id)
      expect(log.details).to include("Something that staff deleted")
      everything = UserHistory.all.map(&:attributes).to_json
      expect(everything).not_to match(/Frost on the marsh|leaving_member/i)
    end

    it "takes only the member out of a row about several" do
      StaffActionLogger.new(admin).log_show_emails([member, critic])
      row = UserHistory.find_by(action: UserHistory.actions[:check_email])
      expect(row.details).to include("Leaving_Member", critic.username)

      close_account(member, admin)

      expect(row.reload.details).to eq("[#{critic.id}] #{critic.username}")
    end

    it "leaves the log of somebody who had the same name before" do
      before =
        UserHistory.create!(
          action: UserHistory.actions[:change_username],
          acting_user_id: admin.id,
          target_user_id: critic.id,
          previous_value: "leaving_member",
          new_value: critic.username,
        )
      deleted =
        UserHistory.create!(
          action: UserHistory.actions[:delete_user],
          acting_user_id: admin.id,
          details: "id: 999999\nusername: Leaving_Member\nname: Somebody else",
        )

      close_account(member, admin)

      expect(before.reload.previous_value).to eq("leaving_member")
      expect(deleted.reload.details).to include("Somebody else")
    end

    it "takes the old title out of other members' reminders" do
      thread = start_thread(member, "Frost on the marsh grass", "secretword")
      bookmark = Fabricate(:bookmark, user: critic, bookmarkable: thread)
      TopicBookmarkable.reminder_handler(bookmark)
      reminder = Notification.where(user: critic).last
      expect(reminder.data).to include("Frost on the marsh", "frost-on-the-marsh")

      close_account(member, admin)

      expect(reminder.reload.data).not_to match(/frost/i)
      expect(reminder.data_hash[:bookmarkable_url]).to include("/t/-/#{thread.id}")
    end

    it "deletes their visits and IP addresses" do
      UserIpAddressHistory.create!(user_id: member.id, ip_address: "10.0.0.1")
      UserProfileView.create!(
        user_id: member.id,
        user_profile_id: critic.id,
        viewed_at: Time.zone.now,
      )
      link = Fabricate(:topic_link)
      click = TopicLinkClick.create!(topic_link: link, user: member, ip_address: "10.0.0.1")

      close_account(member, admin)

      expect(UserIpAddressHistory.where(user_id: member.id)).to be_empty
      expect(UserProfileView.where(user_id: member.id)).to be_empty
      expect(click.reload).to have_attributes(user_id: nil, ip_address: nil)
    end
  end

  describe "other members' posts" do
    fab!(:thread) do
      PostCreator.create!(
        Fabricate(:user, refresh_auto_groups: true),
        title: "A thread by somebody else",
        raw: "My own photograph",
        skip_validations: true,
      ).topic
    end
    let!(:source) { write(member, thread, "secretword") }
    let!(:quoting) { write(critic, thread, "#{quote(thread, post_number: 2)}\n\nI see it too.") }

    it "stay word for word when nothing is ticked" do
      before = everyone_elses

      closure = close_account(member, admin)

      expect(closure.state).to eq("files")
      expect(closure.result).to include("places_taken_out" => 0)
      expect(everyone_elses).to eq(before)
    end

    it "lose only what was ticked, in earlier versions too" do
      SiteSetting.editing_grace_period = 0
      unticked = write(other, thread, "#{quote(thread, post_number: 2)}\n\nSo do I.")
      quoting.revise(critic, { raw: "#{quoting.raw}\n\nAnd more." })
      quoting.reload
      before = everyone_elses(except: [quoting.id])
      dates = quoting.slice(:created_at, :updated_at, :last_version_at, :last_editor_id)

      closure = close_account(member, admin, choose: ["#{quoting.id}-0"])

      expect(closure.state).to eq("files")
      expect(quoting.reload.raw).to eq("I see it too.\n\nAnd more.")
      expect(quoting.cooked).not_to include("secretword")
      expect(quoting.slice(*dates.keys)).to eq(dates)
      expect(quoting.revisions).to be_empty
      expect(everyone_elses(except: [quoting.id])).to eq(before)
      expect(unticked.reload.raw).to include("secretword")
    end

    it "offer the earlier versions when only those quote the member" do
      SiteSetting.editing_grace_period = 0
      quoting.revise(critic, { raw: "Nothing is quoted here any more." })

      entry = preview_of(member)[:others_posts].sole
      expect(entry[:places].map { |place| place[:kind] }).to eq(%w[old_version])

      close_account(member, admin, choose: :all)

      expect(quoting.reload.raw).to eq("Nothing is quoted here any more.")
      expect(quoting.revisions).to be_empty
    end

    it "show a photograph that stays unless it was ticked" do
      upload = image(member, "red")
      showing = write(other, thread, "See ![a|1x1](#{upload.short_url})\n\nIt's good.")
      show(upload, showing)

      entry = preview_of(member)[:others_posts].find { |post| post[:id] == showing.id }
      expect(entry[:places].map { |place| place[:kind] }).to eq(%w[photograph])

      closure = close_account(member, admin)
      Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)

      expect(closure.reload).to have_attributes(state: "closed")
      expect(closure.result).to include("files_kept" => 1)
      expect(Upload.exists?(upload.id)).to eq(true)
      expect(showing.reload.raw).to include(upload.short_url)
    end

    it "offer somebody else's pictures only in the member's own threads" do
      own = start_thread(member, "Frost on the marsh grass", "secretword")
      reworked = image(critic, "green")
      in_theirs = write(critic, own, "Like this:\n\n![a|1x1](#{reworked.short_url})")
      show(reworked, in_theirs)
      unrelated = image(other, "blue")
      elsewhere = write(other, thread, "![a|1x1](#{unrelated.short_url})")
      show(unrelated, elsewhere)

      entries = preview_of(member)[:others_posts]
      expect(entries.map { |entry| entry[:id] }).to contain_exactly(quoting.id, in_theirs.id)

      closure = close_account(member, admin, choose: ["#{in_theirs.id}-0"])
      Jobs::NpnFinishAccountClosure.new.execute(closure_id: closure.id)

      expect(in_theirs.reload.raw).to eq("Like this:")
      expect(Upload.exists?(reworked.id)).to eq(false)
    end

    it "keep their likes, without the member's own" do
      UserActionManager.enable
      PostActionCreator.like(member, quoting)
      PostActionCreator.like(other, quoting)
      PostActionCreator.like(other, source)
      before = other.user_stat.reload.likes_given

      expect(close_account(member, admin).state).to eq("files")

      expect(quoting.reload.like_count).to eq(1)
      expect(PostAction.where(post_id: quoting.id).pluck(:user_id)).to eq([other.id])
      expect(other.user_stat.reload.likes_given).to eq(before - 1)
    end
  end

  describe "when something isn't as it should be" do
    let!(:thread) { start_thread(member, "Frost on the marsh grass", "secretword") }
    let!(:critique) { write(critic, thread, "#{quote(thread)}\n\nThe light is lovely.") }
    let!(:reply) { write(member, thread, "Thank you", reply_to_post_number: 2) }

    # All tables that a run writes to, row by row.
    def everything
      tables = %w[
        posts
        topics
        users
        user_stats
        user_actions
        post_revisions
        post_actions
        post_custom_fields
        topic_custom_fields
        topic_users
        topic_links
        quoted_posts
        upload_references
        uploads
        notifications
        user_histories
        post_search_data
        topic_search_data
      ]
      tables.index_with do |table|
        DB.query_single("SELECT md5(string_agg(t::text, ',' ORDER BY t::text)) FROM #{table} t")
      end
    end

    def start(choose: [])
      closures.start!(
        user: member,
        acting_user: admin,
        digest: preview_of(member)[:digest],
        chosen: choose,
      )
    end

    def run(closure)
      Jobs::NpnCloseAccount.new.execute(closure_id: closure.id, attempt: closure.attempt)
      closure.reload
    end

    def expect_nothing_done(reason, closure = start)
      before = everything
      Jobs::NpnCloseAccount.jobs.clear

      expect_not_enqueued_with(job: :npn_finish_account_closure) { run(closure) }

      expect(closure).to have_attributes(state: "stopped", reason: reason, chosen: [], file_ids: [])
      expect(closure.result).to eq({})
      expect(everything).to eq(before)
    end

    it "stops when another member's post arrived after the page was opened and matters" do
      closure = start
      write(other, thread, "#{quote(thread)}\n\nI think so too.")

      expect_nothing_done("changed", closure)
    end

    it "stops when a message arrived in a conversation that goes whole" do
      conversation = start_conversation(member, "A question for you", "How?", to: critic)
      closure = start
      write(critic, conversation, "Like this.")

      expect_nothing_done("changed", closure)
    end

    it "stops when the member wrote something" do
      closure = start
      write(member, thread, "One more thing")

      expect_nothing_done("changed", closure)
    end

    it "goes on when a new critique says nothing of the member" do
      closure = start
      late = write(other, thread, "I like the colours.")

      expect(run(closure).state).to eq("files")
      expect(Post.find(late.id).raw).to eq("I like the colours.")
    end

    it "stops when the page showed something else than is there" do
      expect_nothing_done("changed", start(choose: ["#{critique.id}-7"]))
    end

    it "stops when the member became staff in the meantime" do
      closure = start
      member.update!(moderator: true)

      expect_nothing_done("staff_account", closure)
    end

    it "stops when the administrator isn't one any more" do
      closure = start
      admin.update!(admin: false)

      expect_nothing_done("not_admin", closure)
    end

    it "undoes everything after a failure at the very end" do
      UserDestroyer.any_instance.stubs(:destroy).raises(StandardError.new("broken"))
      Discourse.expects(:warn_exception)

      expect_nothing_done("failed", start(choose: ["#{critique.id}-0"]))
      expect(User.exists?(member.id)).to eq(true)
    end

    it "undoes everything when another member's post is missing afterwards" do
      closure = start
      callback = Proc.new { |user| Post.where(id: critique.id).delete_all if user.id == member.id }
      plugin = Plugin::Instance.new
      DiscoursePluginRegistry.stubs(:user_destroyer_on_content_deletion_callbacks).returns(
        [callback],
      )

      expect_nothing_done("mismatch", closure)
      expect(Post.exists?(critique.id)).to eq(true)
    end

    it "undoes everything when another member's post reads differently afterwards" do
      closure = start
      callback = Proc.new { Post.where(id: critique.id).update_all("raw = raw || '.'") }
      DiscoursePluginRegistry.stubs(:user_destroyer_on_content_deletion_callbacks).returns(
        [callback],
      )

      expect_nothing_done("mismatch", closure)
    end

    it "deletes nothing while a thread still belongs to the member" do
      PostOwnerChanger.any_instance.stubs(:change_owner!)
      PostDestroyer.any_instance.expects(:destroy).never

      expect_nothing_done("mismatch")
    end

    it "does nothing the second time" do
      closure = start
      run(closure)
      before = everything

      Jobs::NpnCloseAccount.new.execute(closure_id: closure.id, attempt: closure.attempt)

      expect(closure.reload.state).to eq("files")
      expect(everything).to eq(before)
      expect {
        closures.start!(user: member, acting_user: admin, digest: "x", chosen: [])
      }.to raise_error(DiscourseNpnCritiqueEngagement::AccountClosing::Stop, /already_closed/)
    end

    it "can be started again after a stop" do
      closure = start
      write(member, thread, "One more thing")
      run(closure)

      expect(run(start).state).to eq("files")
    end
  end
end
