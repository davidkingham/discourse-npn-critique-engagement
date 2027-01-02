# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # Closes one account, in one database transaction: either all of it happens,
    # or nothing does. Nothing is sent to anybody, because Discourse's jobs and
    # notifications wait for the end of the transaction, and a stop drops them.
    #
    # The order matters. Threads are emptied and handed over first. Only when none
    # of them belongs to the member any more does anything get deleted.
    class Closer
      # How long to wait for somebody who is writing in the same thread.
      LOCK_TIMEOUT = "15s"

      SILENT_EDIT = {
        bypass_bump: true,
        bypass_rate_limiter: true,
        silent: true,
        skip_post_alert: true,
        skip_revision: true,
        skip_staff_log: true,
        skip_validations: true,
      }.freeze

      def initialize(closure)
        @closure = closure
        @attempt = closure.attempt
        @system = ::Discourse.system_user
        @progress = Progress.new(closure.id)
      end

      def run
        # Alive from the first moment, so that nobody can start a second run.
        @progress.start(nil)
        reason = nothing_done_because { AccountClosure.transaction(requires_new: true) { close } }
        # Something can go wrong right after the database has made it final. What
        # counts is what the row says.
        if @closure.reload.done?
          # If this gets lost, a scheduled job goes on with it.
          ::Jobs.enqueue(:npn_finish_account_closure, closure_id: @closure.id)
        else
          stop(reason)
        end
      ensure
        @progress.finish
      end

      private

      def nothing_done_because
        yield
        nil
      rescue Stop => e
        e.reason
      rescue ActiveRecord::LockWaitTimeout, ActiveRecord::Deadlocked
        :busy
      rescue StandardError => e
        ::Discourse.warn_exception(e, message: "NPN account closing: a run failed")
        :failed
      end

      def stop(reason)
        # A run that was given up for dead has no say any more.
        AccountClosure.where(id: @closure.id, state: "running", attempt: @attempt).update_all(
          state: "stopped",
          reason: reason.to_s,
          digest: nil,
          chosen: [],
          updated_at: Time.zone.now,
        )
      end

      def close
        DB.exec("SET LOCAL lock_timeout = '#{LOCK_TIMEOUT}'")
        prepare
        @texts.each { |entry, text| take_out(entry, text) }
        @inventory.official_post_ids.each { |id| hand_over(find_post(id)) }
        @inventory.thread_post_ids.each { |id| empty_and_hand_over(find_post(id)) }
        give_back_topics
        raise Stop.new(:mismatch) if threads_left?

        @traces.detach_likes
        @inventory.reply_ids.each { |id| delete_reply(id) }
        @inventory.whole_topic_ids.each { |id| delete_topic(id) }
        still_working { @traces.remove_likes }
        still_working { @traces.remove }
        still_working { delete_account }
        still_working { @traces.update_like_totals }
        still_working { verify! }
        finish
      end

      # Looks at everything again, because minutes can have passed since the
      # administrator looked.
      def prepare
        @user = User.lock.find_by(id: @closure.user_id) || raise(Stop.new(:changed))
        AccountClosing.check!(@user, User.find_by(id: @closure.acting_user_id))

        @inventory = Inventory.new(@user)
        others_posts = OthersPosts.new(@inventory)
        preview = Preview.new(@user, inventory: @inventory, others_posts: others_posts)
        raise Stop.new(:changed) if preview.digest != @closure.digest

        @texts = others_posts.texts_without(@closure.chosen)
        @rebuild_ids = others_posts.ids_to_rebuild
        @file_ids =
          Files.ids_for(
            @inventory,
            taken_out: @texts.keys.flat_map { |entry| entry.sha1s(@closure.chosen) },
          )
        @traces = Traces.new(@inventory, edited_post_ids: @texts.keys.map { |entry| entry.post.id })
        @counts = @inventory.counts.merge(places_taken_out: @closure.chosen.size)
        @comparison =
          Comparison.new(@inventory, edits: @texts.to_h { |entry, text| [entry.post.id, text] })
        @progress.start(
          @texts.size + @inventory.thread_post_ids.size + @inventory.deleted_post_ids.size,
        )
      end

      # --- Other members' posts ---

      # Takes the ticked places out of a post, and the same out of its old
      # versions, by leaving only the present one. Its dates stay, and so does the
      # name of who edited it last.
      def take_out(entry, text)
        post = find_post(entry.post.id)
        raise Stop.new(:changed) if post.raw != entry.post.raw || post.user_id == @user.id

        kept = post.slice(:updated_at, :last_version_at, :last_editor_id, :edit_reason)
        # Only an old version was ticked when the text is the same.
        revise(post, raw: text) if text != post.raw
        raise Stop.new(:failed) if post.reload.raw != text

        post.revisions.destroy_all
        # Translations of the old text.
        PostLocalization.where(post_id: post.id).destroy_all
        post.update_columns(**kept.symbolize_keys, version: 1, public_version: 1)
        @traces.clear_critique_fields(post, entry.sha1s(@closure.chosen))
        @progress.step
      end

      # --- Threads ---

      def empty_and_hand_over(post)
        raise Stop.new(:changed) if post.user_id != @user.id || !post.is_first_post?

        topic = post.topic
        title = text("removed_title", id: topic.id)
        # Deleted threads are emptied too: Discourse keeps them, and staff can
        # open them.
        revise(post, raw: text("removed"), title: title, featured_link: nil)
        raise Stop.new(:failed) if post.raw != text("removed") || topic.title != title

        @traces.clear_thread(topic, post)
        hand_over(post)
        @progress.step
      end

      def hand_over(post)
        topic = post.topic
        kept = topic.slice(:bumped_at, :updated_at)
        PostOwnerChanger.new(
          post_ids: [post.id],
          topic_id: topic.id,
          new_owner: @system,
          acting_user: @system,
          skip_revision: true,
        ).change_owner!
        # Otherwise every new critique would notify the system account.
        TopicUser.where(topic_id: topic.id, user_id: @system.id).delete_all
        Topic.with_deleted.where(id: topic.id).update_all(**kept.symbolize_keys)
      end

      # Threads that somebody else began, like a reply that staff moved into a
      # thread of its own, go to whoever wrote the first post.
      def give_back_topics
        @inventory.other_owned_topic_ids.each do |id|
          author_id = Post.with_deleted.where(topic_id: id, post_number: 1).pick(:user_id)
          raise Stop.new(:changed) if author_id == @user.id
          Topic.with_deleted.where(id: id).update_all(user_id: author_id || @system.id)
        end
      end

      def threads_left?
        whole = @inventory.whole_topic_ids
        Topic.with_deleted.where(user_id: @user.id).where.not(id: whole).exists? ||
          Post
            .with_deleted
            .where(user_id: @user.id, post_number: 1)
            .where(topic_id: Topic.with_deleted.where.not(id: whole).select(:id))
            .exists?
      end

      # --- Deleting for good ---

      def delete_reply(id)
        post = find_post(id)
        topic = post.topic
        # The one thing that must never happen: deleting a first post deletes
        # everyone's posts in the thread.
        raise Stop.new(:mismatch) if post.user_id != @user.id || (topic && post.is_first_post?)

        bumped_at = topic&.bumped_at
        destroy_post(post)
        Topic.with_deleted.where(id: topic.id).update_all(bumped_at: bumped_at) if topic
        @progress.step
      end

      def delete_topic(id)
        topic = Topic.with_deleted.lock.find_by(id: id) || raise(Stop.new(:changed))
        posts = Post.with_deleted.where(topic_id: id).order(:post_number, :id).to_a
        expected = @inventory.whole_topic_post_ids[id] || []
        # A message that came in since the administrator looked.
        raise Stop.new(:changed) if posts.map(&:id).sort != expected
        if !topic.private_message? || [@user.id, @system.id].exclude?(topic.user_id)
          raise Stop.new(:mismatch)
        end

        # The first post last. Deleting it deletes whatever is left.
        posts.reverse_each do |post|
          post.topic = topic
          destroy_post(post)
          @progress.step
        end
        # One that has lost its first post is still there.
        Topic.with_deleted.find_by(id: id)&.destroy!
      end

      # `permanent` without the site setting for it, which stays off.
      def destroy_post(post)
        PostDestroyer.new(
          @system,
          post,
          force_destroy: true,
          defer_flags: true,
          skip_staff_log: true,
          context: "account closed",
        ).destroy
      end

      def delete_account
        raise Stop.new(:mismatch) if anything_left?

        # Parts of Discourse that keep members' words somewhere else, like chat.
        DiscoursePluginRegistry.user_destroyer_on_content_deletion_callbacks.each do |callback|
          callback.call(@user, Guardian.new(@system), {})
        end
        # Nothing is left to count. Discourse refuses to delete somebody who has
        # old posts, and these columns are where it looks first.
        @user.user_stat&.update!(post_count: 0, topic_count: 0, first_post_created_at: nil)
        @user.reload
        UserDestroyer.new(@system).destroy(@user, quiet: true) || raise(Stop.new(:failed))
      end

      def anything_left?
        Post.with_deleted.where(user_id: @user.id).exists? ||
          Topic.with_deleted.where(user_id: @user.id).exists?
      end

      # --- The end ---

      def verify!
        raise Stop.new(:mismatch) if User.exists?(id: @user.id) || anything_left?
        @traces.remove_leftovers
        @comparison.verify!
      end

      def finish
        now = Time.zone.now
        ours =
          AccountClosure.where(id: @closure.id, state: "running", attempt: @attempt).update_all(
            state: "files",
            digest: nil,
            chosen: [],
            file_ids: @file_ids,
            follow_up:
              FollowUp.list(
                inventory: @inventory,
                traces: @traces,
                edited: @texts.keys.map(&:post),
                rebuild_ids: @rebuild_ids,
              ),
            result:
              @counts.merge(
                compared_posts: @comparison.size,
                changed_meanwhile: @comparison.changed_meanwhile,
              ),
            closed_at: now,
            updated_at: now,
          )
        raise Stop.new(:already_running) if ours != 1

        StaffActionLogger.new(@closure.acting_user).log_custom(
          LOG_TYPE,
          { account_number: @user.id },
        )
      end

      # --- Helpers ---

      # Parts without a count of their own, which take long on a big forum.
      def still_working
        @progress.keep_alive
        yield
      end

      # Locks the thread and the post, so that nobody can write in the thread or
      # change the post until the end.
      def find_post(id)
        post = Post.with_deleted.find_by(id: id) || raise(Stop.new(:changed))
        topic = Topic.with_deleted.lock.find_by(id: post.topic_id)
        post = Post.with_deleted.lock.find_by(id: id) || raise(Stop.new(:changed))
        post.topic = topic
        post
      end

      def revise(post, fields)
        post.revise(@system, fields, SILENT_EDIT) || post.errors.empty? || raise(Stop.new(:failed))
      end

      def text(key, **args)
        I18n.with_locale(SiteSetting.default_locale) do
          I18n.t("npn_critique_engagement.account_closing.#{key}", **args)
        end
      end
    end
  end
end
