# frozen_string_literal: true

require_relative "../support/account_closing_helpers"

describe DiscourseNpnCritiqueEngagement::Admin::AccountClosuresController do
  include AccountClosingHelpers

  fab!(:admin)
  fab!(:moderator)
  fab!(:member) { Fabricate(:user, username: "Leaving_Member", refresh_auto_groups: true) }
  fab!(:critic) { Fabricate(:user, refresh_auto_groups: true) }

  let(:path) { "/admin/plugins/critique-engagement/close-account/#{member.id}" }

  before { SiteSetting.npn_critique_engagement_enabled = true }

  def press(**overrides)
    get "#{path}.json"
    digest = response.parsed_body.dig("preview", "digest")
    post "#{path}.json", params: { username: "leaving_member", digest: digest, **overrides }
  end

  describe "who may use it" do
    it "is for administrators only" do
      [nil, member, critic, moderator].each do |user|
        user ? sign_in(user) : sign_out
        get "#{path}.json"
        expect(response.status).to eq(404)
        get "#{path}/status.json"
        expect(response.status).to eq(404)
        post "#{path}.json", params: { username: member.username, digest: "x" }
        expect(response.status).to eq(404)
        post "#{path}/files.json"
        expect(response.status).to eq(404)
      end
      expect(closures.count).to eq(0)
    end
  end

  context "for an administrator" do
    before { sign_in(admin) }

    it "shows what would happen and changes nothing" do
      thread = start_thread(member, "Frost on the marsh grass", "My photograph")
      quote =
        write(
          critic,
          thread,
          "[quote=\"Leaving_Member, post:1, topic:#{thread.id}\"]\nMy\n[/quote]\n\nGood.",
        )
      start_conversation(member, "A question for you", "How do you print?", to: critic)
      before = [Post.maximum(:updated_at), Post.count, Topic.count, UserHistory.count]

      get "#{path}.json"

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["refusal"]).to eq(nil)
      expect(json["user"]["username"]).to eq("Leaving_Member")
      expect(json["preview"]["counts"]).to include(
        "threads" => 1,
        "critiques" => 1,
        "conversations" => 1,
      )
      expect(json["preview"]["emails"]).to eq([member.email])
      expect(json["preview"]["conversations"].first["title"]).to eq("A question for you")
      shown = json["preview"]["others_posts"]
      expect(shown.map { |entry| entry["id"] }).to eq([quote.id])
      expect(shown.first["places"].first).to include("key" => "#{quote.id}-0", "kind" => "quote")
      expect([Post.maximum(:updated_at), Post.count, Topic.count, UserHistory.count]).to eq(before)
      expect(closures.count).to eq(0)
    end

    it "names the years of the Editors' Picks file that have the member's name" do
      years = ->(user) do
        get "/admin/plugins/critique-engagement/close-account/#{user.id}.json"
        response.parsed_body.dig("preview", "archive_years")
      end
      # A winner, a Photographer of the Year, and two winners without a username.
      expect(years.(Fabricate(:user, username: "Dan_Kearl", name: nil))).to include(2022)
      expect(years.(Fabricate(:user, username: "Ed_McGuirk", name: nil))).to include(2021)
      expect(years.(Fabricate(:user, username: "Jim_DeWitt", name: nil))).to include(2018)
      expect(years.(Fabricate(:user, username: "owlet", name: "Jim Hansen"))).to include(2018)
      expect(years.(Fabricate(:user, username: "nobody_there", name: ""))).to eq([])
    end

    it "lists the member's posts that other people wrote in" do
      own = start_thread(member, "Frost on the marsh grass", "My photograph")
      own.first_post.revise(member, { raw: "My photograph, raw: 3" }, force_new_version: true)
      own.first_post.revise(moderator, { title: "Frost on the grass" }, force_new_version: true)
      own.first_post.revise(Discourse.system_user, { raw: "My picture" }, force_new_version: true)
      wiki = start_thread(member, "Good places near the coast", "A list for all of us")
      wiki.first_post.revise(critic, { raw: "A longer list for all of us" })
      reply = write(member, own, "I used a long exposure")
      reply.revise(moderator, { raw: "I used a longer exposure" })
      given = write(critic, own, "Something by somebody else")
      give(given, member)
      deleted = start_thread(member, "A thread that staff deleted", "Some words")
      deleted.first_post.revise(critic, { raw: "Some more words" })
      PostDestroyer.new(moderator, deleted.first_post.reload, context: "old").destroy
      category = Fabricate(:category_with_definition, user: member)
      category.topic.first_post.revise(moderator, { raw: "What this category is for" })

      get "#{path}.json"

      shared = response.parsed_body["preview"]["shared_posts"]
      expect(shared.map { |post| post["id"] }).to contain_exactly(
        wiki.first_post.id,
        reply.id,
        given.id,
        Post.with_deleted.find_by(topic_id: deleted.id, post_number: 1).id,
      )
      expect(shared.find { |post| post["id"] == reply.id }).to include(
        "title" => own.reload.title,
        "url" => reply.url,
      )
      expect(shared.map { |post| post["url"] }).to all(start_with("/t/"))
    end

    it "starts one run when the name was typed" do
      press(chosen: "1-0,2-1")

      expect(response.status).to eq(202)
      closure = closures.find_by(user_id: member.id)
      expect(closure).to have_attributes(
        state: "waiting",
        acting_user_id: admin.id,
        chosen: %w[1-0 2-1],
      )
      expect_job_enqueued(job: :npn_close_account, args: { closure_id: closure.id, attempt: 1 })
    end

    it "does nothing with a wrong name, or without one" do
      press(username: "Leaving_Membe")
      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("isn't this member's username")

      post "#{path}.json", params: { digest: "x" }
      expect(response.status).to eq(400)
      expect(closures.count).to eq(0)
      expect(Jobs::NpnCloseAccount.jobs).to be_empty
    end

    it "doesn't start a second run on a second press" do
      press
      press(digest: "x")

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("is being closed right now")
      expect(Jobs::NpnCloseAccount.jobs.size).to eq(1)
    end

    it "refuses staff, the system account, bots and the administrator's own account" do
      bot = Fabricate(:user, id: -4321)
      [moderator, Fabricate(:admin), admin, Discourse.system_user, bot].each do |user|
        address = "/admin/plugins/critique-engagement/close-account/#{user.id}.json"

        get address
        expect(response.parsed_body["refusal"]).to be_present
        expect(response.parsed_body["preview"]).to eq(nil)

        post address, params: { username: user.username, digest: "x" }
        expect(response.status).to eq(422)
      end
      expect(closures.count).to eq(0)
    end

    it "still tells how it went when the account is gone" do
      close_account(member, admin)

      get "#{path}.json"

      json = response.parsed_body
      expect(json["user"]).to eq(nil)
      expect(json["closure"]).to include("state" => "files", "closed_by" => admin.username)
      expect(json["closure"]["closed_at"]).to be_present
      expect(response.body).not_to include("Leaving_Member")

      post "#{path}.json", params: { username: "Leaving_Member", digest: "x" }
      expect(response.status).to eq(404)
    end

    it "says that a run was interrupted, and allows a new one" do
      press
      closure = closures.find_by(user_id: member.id)
      closure.update_columns(state: "running", updated_at: 11.minutes.ago)

      get "#{path}/status.json"
      expect(response.parsed_body["closure"]).to include(
        "state" => "stopped",
        "reason" => "interrupted",
      )

      press
      expect(response.status).to eq(202)
      expect(closure.reload).to have_attributes(state: "waiting", attempt: 2)
      # The old job comes back to life.
      Jobs::NpnCloseAccount.new.execute(closure_id: closure.id, attempt: 1)
      expect(closure.reload.state).to eq("waiting")
      expect(User.exists?(member.id)).to eq(true)
    end

    it "doesn't start any more once it said that it never started" do
      press
      closure = closures.find_by(user_id: member.id)
      closure.update_columns(updated_at: 11.minutes.ago)

      get "#{path}/status.json"
      expect(response.parsed_body["closure"]).to include(
        "state" => "stopped",
        "reason" => "never_started",
      )

      Jobs::NpnCloseAccount.new.execute(closure_id: closure.id, attempt: 1)
      expect(User.exists?(member.id)).to eq(true)
    end

    it "answers when a closure was stopped and the account was deleted in another way" do
      press
      closures.find_by(user_id: member.id).update_columns(state: "stopped", reason: "changed")
      UserDestroyer.new(admin).destroy(member, delete_posts: true)

      get "#{path}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).not_to include("user", "preview")
    end

    it "tries the files again" do
      closure = close_account(member, admin)
      closure.update!(result: { "files_failed" => 1 })

      post "#{path}/files.json"

      expect(response.status).to eq(202)
      expect(closure.reload.result["files_failed"]).to eq(0)
      expect_job_enqueued(job: :npn_finish_account_closure, args: { closure_id: closure.id })
    end

    it "opens the page's address" do
      get "/admin/plugins/discourse-npn-critique-engagement/close-account/#{member.id}"
      expect(response.status).to eq(200)
    end
  end
end
