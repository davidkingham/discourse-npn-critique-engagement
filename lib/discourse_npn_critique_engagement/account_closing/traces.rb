# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # What Discourse and NPN's plugins keep about a member and their threads in
    # other places than posts. Rows that are only about the member are deleted. In
    # rows that somebody else needs, like the record of what a moderator did, the
    # member's name and words are blanked.
    class Traces
      # What the submission form and the critique tools need to know about a thread,
      # and what says nothing about the photograph.
      KEPT_TOPIC_FIELDS = %w[
        npn_critique_image_version_schema
        npn_critique_style
        npn_critique_type
        npn_discussion_prompt_week
        npn_feedback_focus
        npn_submission_schema_version
        npn_submission_type
        npn_weekly_challenge_dates
        npn_weekly_challenge_id
        npn_weekly_challenge_slug
        npn_weekly_challenge_title
        npn_wordpress_challenge_id
        npn_wordpress_challenge_url
      ].freeze
      NPN_TOPIC_FIELDS = %w[npn\\_% revised\\_image% location has\\_geo\\_location].freeze

      # The critique editor's copies of what's in a critique.
      CRITIQUE_FIELDS = %w[npn_visual_notes npn_processing_example].freeze

      NAME_KEYS = %w[
        original_username
        display_username
        username
        mentioned_by_username
        invited_by_username
      ].freeze

      # Addresses of the member's threads and profile, for clearing link previews.
      attr_reader :addresses

      def initialize(inventory, edited_post_ids:)
        @inventory = inventory
        @user = inventory.user
        @user_id = @user.id
        @usernames = AccountClosing.usernames(@user)
        @emails = @user.user_emails.pluck(:email)
        @edited_post_ids = edited_post_ids
        @deleted_post_ids = inventory.deleted_post_ids
        @post_ids = (inventory.post_ids + @deleted_post_ids).uniq
        @thread_ids = inventory.thread_ids
        @whole_topic_ids = inventory.whole_topic_ids
        @addresses =
          @usernames.map { |name| "#{::Discourse.base_url}/u/#{User.normalize_username(name)}" }
        Topic
          .with_deleted
          .where(id: @thread_ids + @whole_topic_ids)
          .find_each { |topic| @addresses << topic.url }
      end

      # --- One thread ---

      # Everything around the first post that holds its words or its photograph.
      def clear_thread(topic, post)
        post.revisions.destroy_all
        post.update_columns(
          version: 1,
          public_version: 1,
          image_upload_id: nil,
          edit_reason: nil,
          raw_email: nil,
          action_code: nil,
        )
        UploadReference.where(target_type: "Post", target_id: post.id).delete_all
        UploadReference.where(target_type: "Topic", target_id: topic.id).delete_all
        PostCustomField.where(post_id: post.id).delete_all
        PostHotlinkedMedia.where(post_id: post.id).delete_all
        PostLocalization.where(post_id: post.id).destroy_all
        TopicLink.where(post_id: post.id).destroy_all
        QuotedPost.where(post_id: post.id).delete_all
        UserAction.where(target_post_id: post.id, action_type: UserAction::MENTION).delete_all
        ::Poll.where(post_id: post.id).destroy_all if defined?(::Poll)

        Topic
          .with_deleted
          .where(id: topic.id)
          .update_all(
            image_upload_id: nil,
            og_image_upload_id: nil,
            excerpt: nil,
            featured_link: nil,
          )
        TopicLocalization.where(topic_id: topic.id).destroy_all
        PostSearchData.where(post_id: post.id).delete_all
        TopicSearchData.where(topic_id: topic.id).delete_all
        TopicEmbed.with_deleted.where(topic_id: topic.id).delete_all
        PublishedPage.where(topic_id: topic.id).destroy_all
        TopicCustomField
          .where(topic_id: topic.id)
          .where("name LIKE ANY (ARRAY[?])", NPN_TOPIC_FIELDS)
          .where.not(name: KEPT_TOPIC_FIELDS)
          .delete_all
        ::Locations::TopicLocation.where(topic_id: topic.id).delete_all if locations?
        clear_ai_records(topic, post) if defined?(::DiscourseAi::AiApiAuditLogCleaner)
      end

      # The critique editor can put the picture back from its own copy.
      def clear_critique_fields(post, sha1s)
        return if sha1s.empty?

        marks = sha1s.flat_map { |sha1| [sha1, Upload.base62_sha1(sha1)] }
        PostCustomField
          .where(post_id: post.id, name: CRITIQUE_FIELDS)
          .select { |field| marks.any? { |mark| field.value.to_s.include?(mark) } }
          .each(&:destroy!)
      end

      # --- Likes ---

      # Discourse takes each like off its counts when a post goes, one member and
      # one like at a time, and would hold up those members' own page views until
      # the end. So this puts the numbers aside for update_like_totals.
      def detach_likes
        public_actions =
          UserAction.where.not(
            target_topic_id:
              Topic.with_deleted.where(archetype: Archetype.private_message).select(:id),
          )
        @fewer_given =
          public_actions
            .where(action_type: UserAction::LIKE, target_post_id: @deleted_post_ids)
            .where.not(user_id: @user_id)
            .group(:user_id)
            .count
        @fewer_received =
          public_actions
            .where(action_type: UserAction::WAS_LIKED, acting_user_id: @user_id)
            .where.not(user_id: [@user_id, ::Discourse::SYSTEM_USER_ID])
            .group(:user_id)
            .count

        UserAction.where(target_post_id: @deleted_post_ids).delete_all
        UserAction.where(target_topic_id: @whole_topic_ids).delete_all
        UserAction.where(
          acting_user_id: @user_id,
          action_type: [UserAction::LIKE, UserAction::WAS_LIKED],
        ).delete_all
      end

      # The member's own likes and awards on other members' posts.
      def remove_likes
        likes =
          PostAction.with_deleted.where(
            user_id: @user_id,
            post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
          )
        post_ids = likes.pluck(:post_id)
        likes.delete_all

        if defined?(::DiscourseReactions::ReactionUser)
          given = ::DiscourseReactions::ReactionUser.where(user_id: @user_id)
          post_ids |= given.pluck(:post_id)
          reaction_ids = given.pluck(:reaction_id)
          given.delete_all
          ::DiscourseReactions::Reaction
            .where(id: reaction_ids)
            .find_each do |reaction|
              left = reaction.reaction_users.count
              left.zero? ? reaction.destroy! : reaction.update_columns(reaction_users_count: left)
            end
        end
        return if post_ids.empty?

        Post.recalculate_like_counts!(post_ids)
        topic_ids = Post.with_deleted.where(id: post_ids).distinct.pluck(:topic_id)
        Topic.recalculate_like_counts!(topic_ids) if topic_ids.any?
      end

      def update_like_totals
        { likes_given: @fewer_given, likes_received: @fewer_received }.each do |column, numbers|
          numbers
            .group_by(&:last)
            .sort
            .each do |number, rows|
              UserStat.where(user_id: rows.map(&:first).sort).update_all(
                ["#{column} = GREATEST(0, #{column} - ?)", number],
              )
            end
        end
      end

      # --- Everything else ---

      # While the member's row is still there.
      def remove
        remove_reviews
        remove_notifications
        remove_mail
        remove_visits
        remove_plugin_records
        remove_from_galleries

        remove_topic_records
        SearchLog.where(user_id: @user_id).delete_all
        # A note like "@name was invited", in somebody else's thread.
        PostCustomField.where(name: "action_code_who", value: @usernames).delete_all
        TopicTimer
          .with_deleted
          .where(user_id: @user_id)
          .update_all(user_id: ::Discourse::SYSTEM_USER_ID)
        TopicLink.where(link_topic_id: @thread_ids).update_all(title: nil)
        exports = UserExport.where(user_id: @user_id)
        # What else says that a file is in use. Discourse deletes drafts without it.
        @upload_targets = {
          "Draft" => Draft.where(user_id: @user_id).pluck(:id),
          "User" => [@user_id],
          "UserExport" => exports.pluck(:id),
          "UserProfile" => [@user_id],
          "UserAvatar" => UserAvatar.where(user_id: @user_id).pluck(:id),
        }
        # Not `destroy`, which deletes the file before anything is final.
        exports.delete_all
      end

      # After the account is gone. Deleting it writes the name into the log.
      def remove_leftovers
        @upload_targets.each do |type, ids|
          UploadReference.where(target_type: type, target_id: ids).delete_all
        end
        Topic
          .with_deleted
          .where(last_post_user_id: @user_id)
          .find_each do |topic|
            Topic.reset_highest(topic.id)
            Topic
              .with_deleted
              .where(id: topic.id, last_post_user_id: @user_id)
              .update_all(last_post_user_id: ::Discourse::SYSTEM_USER_ID)
          end
        Post.with_deleted.where(reply_to_user_id: @user_id).update_all(reply_to_user_id: nil)
        blank_log
      end

      private

      # What Discourse leaves behind of posts and topics that are deleted for good.
      def remove_topic_records
        [
          PostTiming,
          TopicAllowedGroup,
          TopicAllowedUser,
          TopicSearchData,
          TopicUser,
          TopicViewItem,
          UnsubscribeKey,
        ].each { |model| model.where(topic_id: @whole_topic_ids).delete_all }
        PostReply
          .where(post_id: @deleted_post_ids)
          .or(PostReply.where(reply_post_id: @deleted_post_ids))
          .delete_all
        UnsubscribeKey.where(post_id: @post_ids).delete_all
        # Notes of posts that staff moved hold the titles of both threads.
        MovedPost
          .where(old_topic_id: @whole_topic_ids)
          .or(MovedPost.where(new_topic_id: @whole_topic_ids))
          .or(MovedPost.where(new_post_id: @deleted_post_ids))
          .delete_all
        MovedPost.where(old_topic_id: @thread_ids).update_all(old_topic_title: nil)
        MovedPost.where(new_topic_id: @thread_ids).update_all(new_topic_title: "")
        MovedPost.where(post_user_id: @user_id).update_all(post_user_id: nil)
        PostSearchData.where(post_id: @deleted_post_ids).delete_all
        # How long they typed, and on what device.
        PostStat.where(post_id: @post_ids).delete_all
      end

      def remove_reviews
        Reviewable.where(target_created_by_id: @user_id).destroy_all
        Reviewable.where(target_type: "User", target_id: @user_id).destroy_all
        Reviewable.where(topic_id: @whole_topic_ids).destroy_all
      end

      def remove_notifications
        names = @usernames.flat_map { |name| [name, User.normalize_username(name)] }.uniq
        Notification.where(topic_id: @whole_topic_ids).delete_all
        Notification.where(
          NAME_KEYS.map { |key| "data::jsonb ->> '#{key}' IN (:names)" }.join(" OR "),
          names:,
        ).delete_all
        # "You and two others": the second name of several.
        Notification.where("data::jsonb ->> 'username2' IN (?)", names).update_all(
          "data = (data::jsonb - 'username2' - 'name2')::text",
        )
        Notification.where(topic_id: @thread_ids).update_all(<<~SQL)
          data = (
            data::jsonb || jsonb_build_object(
              'topic_title', (SELECT title FROM topics WHERE topics.id = notifications.topic_id)
            )
          )::text
        SQL
        # Reminders of bookmarks have the title twice, once in the address.
        Notification
          .where(topic_id: @thread_ids)
          .where("jsonb_exists(data::jsonb, 'bookmarkable_url')")
          .update_all(<<~'SQL')
            data = (
              data::jsonb || jsonb_build_object(
                'title', data::jsonb -> 'topic_title',
                'bookmarkable_url',
                regexp_replace(data::jsonb ->> 'bookmarkable_url', '/t/[^/]+/([0-9]+)', '/t/-/\1')
              )
            )::text
          SQL
      end

      def remove_mail
        EmailLog.where(user_id: @user_id).or(EmailLog.where(to_address: @emails)).delete_all
        EmailLog.where(post_id: @post_ids).delete_all
        SkippedEmailLog.where(user_id: @user_id).delete_all
        IncomingEmail
          .where(user_id: @user_id)
          .or(IncomingEmail.where(post_id: @post_ids))
          .or(IncomingEmail.where(from_address: @emails))
          .delete_all
        PostReplyKey.where(user_id: @user_id).delete_all
        UnsubscribeKey.where(user_id: @user_id).delete_all
      end

      # Where they came from, what they looked at, and their IP addresses. The
      # numbers that count visits and clicks stay.
      def remove_visits
        UserIpAddressHistory.where(user_id: @user_id).delete_all
        BrowserPageviewEvent.where(user_id: @user_id).delete_all
        McpAuditLog.where(user_id: @user_id).delete_all
        UserProfileView.where(user_id: @user_id).delete_all
        UserProfileView.where(user_profile_id: @user_id).delete_all
        TopicLinkClick.where(user_id: @user_id).update_all(user_id: nil, ip_address: nil)
        IncomingLink.where(current_user_id: @user_id).update_all(
          current_user_id: nil,
          ip_address: nil,
        )
        IncomingLink.where(user_id: @user_id).update_all(user_id: nil)
      end

      def remove_plugin_records
        [Score, MonthlySnapshot, OutreachLog, OutreachClaim, OutreachExclusion].each do |model|
          model.where(user_id: @user_id).delete_all
        end
        # A pick that is still waiting would write to the member.
        PendingPick.where(topic_id: @thread_ids + @whole_topic_ids).delete_all
        # Critiques they began in the workspace and never posted.
        PluginStoreRow
          .where(plugin_name: "discourse-npn-critique-reply")
          .where("starts_with(key, ?)", "draft:user:#{@user_id}:topic:")
          .delete_all
        # What staff wrote down about them.
        PluginStoreRow.where(plugin_name: "user_notes", key: "notes:#{@user_id}").delete_all
        # Who sent which video to Vimeo.
        PluginStoreRow
          .where(plugin_name: "discourse-npn-vimeo-upload", type_name: "JSON")
          .where("starts_with(key, 'video:')")
          .where("value::jsonb ->> 'user_id' = ?", @user_id.to_s)
          .delete_all
        # Without its submission form. The form's own plugin deletes its records
        # with the account, if it has learned to.
        if defined?(::DiscourseNpnSubmissions::Submission) &&
             !defined?(::DiscourseNpnSubmissions::MemberCopies)
          ::DiscourseNpnSubmissions::Submission.where(user_id: @user_id).destroy_all
        end
      end

      # Past winners keep their place, without the name and the photograph.
      def remove_from_galleries
        YearEndEntry.where(topic_id: @thread_ids).update_all(note: nil)
        YearEndGallery.lock.find_each do |gallery|
          categories = gallery.categories.deep_dup
          categories
            .flat_map { |category| category["winners"] }
            .each do |winner|
              next if @thread_ids.exclude?(winner["topic_id"])
              winner.slice!("place", "topic_id")
            end
          recognized = gallery.recognition_user_id == @user_id
          next if categories == gallery.categories && !recognized

          gallery.categories = categories
          gallery.assign_attributes(recognition_user_id: nil, recognition_text: nil) if recognized
          gallery.save!
        end
      end

      # Who did what and when stays. What the member wrote, and who they were,
      # doesn't.
      def blank_log
        # Deleting the account wrote the name at the end of all of these.
        UserHistory
          .where(acting_user_id: @user_id, action: UserHistory.staff_action_ids)
          .where("details LIKE ?", "%\nuser\\_id: #{@user_id}\nusername: %")
          .update_all(
            [
              "details = NULLIF(regexp_replace(details, ?, ''), '')",
              "\nuser_id: #{@user_id}\nusername: [^\n]*$",
            ],
          )
        # The title of the thread, where staff deleted somebody else's post.
        UserHistory
          .where(post_id: Post.with_deleted.where(topic_id: @thread_ids).select(:id))
          .where("details LIKE ?", "%\ntopic: %")
          .update_all(["details = regexp_replace(details, ?, ?)", "\ntopic: [^\n]*", "\ntopic: -"])

        # Somebody looked at a page of members with their email addresses. The row
        # has a line for each of them.
        UserHistory
          .where(action: UserHistory.actions[:check_email])
          .where("details LIKE ?", "%[#{@user_id}] %")
          .update_all(
            ["details = regexp_replace(details, ?, '', 'gn')", "^\\[#{@user_id}\\] .*$\n?"],
          )

        # Found by name only. Somebody else can have had the name before.
        named =
          UserHistory
            .where(target_user_id: [nil, @user_id], created_at: @user.created_at..)
            .where.not(action: UserHistory.actions[:delete_user])
        names = @usernames.map(&:downcase)
        %w[previous_value new_value].each do |column|
          named.where("lower(#{column}) IN (?)", names).update_all(column => nil)
        end

        rows = [
          UserHistory.where(target_user_id: @user_id),
          # Somebody who was a moderator once: their decisions stay readable.
          UserHistory
            .where(acting_user_id: @user_id)
            .where.not(action: UserHistory.staff_action_ids),
          UserHistory.where(post_id: @post_ids + @edited_post_ids),
          UserHistory.where(topic_id: @thread_ids + @whole_topic_ids),
          UserHistory.where(email: @emails),
          named.where("lower(subject) IN (?)", names),
          # Posts that staff deleted for good earlier, and deleting the account.
          *@usernames.map do |name|
            name = UserHistory.sanitize_sql_like(name)
            named.where(
              "details ILIKE ANY (ARRAY[:details]) OR context ILIKE :context",
              details: [
                "user: #{name} (%",
                "user: #{name}\n%",
                "%\nuser: #{name} (%",
                "%\nuser: #{name}\n%",
                "%\nusername: #{name}",
                "%\nusername: #{name}\n%",
                "%@#{name}",
              ],
              context: "%deleted\\_username: #{name}\n%",
            )
          end,
        ].reduce(:or)
        rows.update_all(
          details: nil,
          context: nil,
          previous_value: nil,
          new_value: nil,
          subject: nil,
          email: nil,
          ip_address: nil,
        )
      end

      # What the forum's AI tools were sent, and what they wrote, about a thread.
      def clear_ai_records(topic, post)
        ::DiscourseAi::AiApiAuditLogCleaner.delete_for_topic(topic.id)
        ::DiscourseAi::AiApiAuditLogCleaner.delete_for_post(post.id)
        ::DiscourseAi::PostImageCaptions.delete_for_post(post.id)
        ::AiSummary.where(target_type: "Topic", target_id: topic.id).delete_all
      end

      def locations?
        defined?(::Locations::TopicLocation)
      end
    end
  end
end
