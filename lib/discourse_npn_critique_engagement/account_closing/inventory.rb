# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # What a member has on the forum, sorted by what has to happen to it. Counts
    # deleted posts and threads too, because Discourse still stores those. Only
    # reads.
    class Inventory
      # The note that Discourse leaves when staff turn a thread into a conversation.
      CONVERTED = %w[private_topic public_topic].freeze

      attr_reader :user

      def initialize(user)
        @user = user
      end

      # Conversations that the member started. They go whole, with everyone's
      # messages in them, so there has to be proof: Discourse notes a subtype when
      # somebody writes a conversation, and none when staff turn a thread into one
      # or move posts into a new one. Without it, or with a sign that the posts
      # came from somewhere else, a conversation is treated as a thread, because
      # other members' critiques can be in it.
      def conversation_ids
        @conversation_ids ||=
          Topic
            .with_deleted
            .where(archetype: Archetype.private_message, user_id: user.id)
            .where.not(subtype: nil)
            .where(id: first_posts_scope.select(:topic_id))
            .where.not(id: mixed_topics)
            .order(:bumped_at, :id)
            .pluck(:id)
      end

      # Messages that the forum itself sent to this member and nobody else. They
      # can hold the member's words, like a copy of a post that was taken down.
      # And the message with an archive of everything the member wrote, which an
      # administrator can have asked for.
      def automatic_message_ids
        @automatic_message_ids ||= (system_message_ids + export_message_ids).uniq
      end

      # Conversations of the member's that keep everyone else's messages.
      def doubtful_conversation_ids
        @doubtful_conversation_ids ||=
          Topic
            .with_deleted
            .where(id: thread_ids, archetype: Archetype.private_message)
            .order(:created_at, :id)
            .pluck(:id)
      end

      # The only topics that are deleted whole.
      def whole_topic_ids
        @whole_topic_ids ||= conversation_ids + automatic_message_ids
      end

      # First posts that stay, emptied, as the system account's.
      def thread_post_ids
        @thread_post_ids ||=
          first_posts_scope
            .where.not(topic_id: whole_topic_ids + official_topic_ids)
            .pluck(:topic_id, :id)
            .then { |rows| in_order_of_activity(rows) }
      end

      # First posts that describe a category, or are one of the forum's own pages.
      # They change owner and keep their text.
      def official_post_ids
        @official_post_ids ||= first_posts_scope.where(topic_id: official_topic_ids).pluck(:id)
      end

      # Everything else the member wrote: replies, and messages in conversations
      # that somebody else started.
      def reply_ids
        @reply_ids ||=
          posts
            .where.not(topic_id: whole_topic_ids)
            .where.not(id: thread_post_ids + official_post_ids)
            .pluck(:topic_id, :id)
            .then { |rows| in_order_of_activity(rows) }
      end

      def thread_ids
        @thread_ids ||= Post.with_deleted.where(id: thread_post_ids).pluck(:topic_id)
      end

      # Threads that are the member's by name only. Somebody else wrote the first
      # post, or nobody did any more.
      def other_owned_topic_ids
        @other_owned_topic_ids ||=
          Topic
            .with_deleted
            .where(user_id: user.id)
            .where.not(id: whole_topic_ids + thread_ids + official_topic_ids)
            .pluck(:id)
      end

      def post_ids
        @post_ids ||= posts.pluck(:id)
      end

      # {topic id => [post ids]} of everyone's messages in the topics that go whole.
      def whole_topic_post_ids
        @whole_topic_post_ids ||=
          Post
            .with_deleted
            .where(topic_id: whole_topic_ids)
            .order(:id)
            .pluck(:topic_id, :id)
            .group_by(&:first)
            .transform_values { |rows| rows.map(&:last) }
      end

      # The member's posts with something in them that other people wrote, like a
      # wiki, a correction by staff, or a post that staff gave to the member. All of
      # it goes with the post, so somebody has to be able to look first.
      def shared_post_ids
        @shared_post_ids ||= (given_post_ids + edited_by_others_ids - official_post_ids).uniq.sort
      end

      # Every post that will be deleted for good.
      def deleted_post_ids
        reply_ids + whole_topic_post_ids.values.flatten
      end

      def photographs
        Upload.by_users.where(user_id: user.id)
      end

      def counts
        in_threads = others_posts.where(topic_id: thread_ids, post_type: Post.types[:regular])
        private_ids = Topic.with_deleted.where(archetype: Archetype.private_message).select(:id)
        {
          threads: thread_post_ids.size,
          threads_with_critiques: in_threads.distinct.count(:topic_id),
          critiques: in_threads.count,
          replies: Post.with_deleted.where(id: reply_ids).where.not(topic_id: private_ids).count,
          messages: Post.with_deleted.where(id: reply_ids, topic_id: private_ids).count,
          automatic_messages: automatic_message_ids.size,
          conversations: conversation_ids.size,
          conversation_messages:
            others_posts(with_deleted: true).where(topic_id: conversation_ids).count,
          photographs: photographs.count,
          likes_given:
            PostAction.where(
              user_id: user.id,
              post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
            ).count,
        }
      end

      # Changes with every post, edit or message that would make the preview wrong.
      def digest
        rows = DB.query_single(<<~SQL, user_id: user.id, topic_ids: whole_topic_ids.presence || [0])
          SELECT md5(string_agg(
            concat_ws(':', id, topic_id, post_number, user_id, md5(raw), deleted_at), ',' ORDER BY id
          ))
          FROM posts
          WHERE user_id = :user_id OR topic_id IN (:topic_ids)
        SQL
        threads = [whole_topic_ids, thread_post_ids, official_post_ids, other_owned_topic_ids].map(
          &:sort
        )
        Digest::SHA256.hexdigest([user.id, user.username, rows, threads].to_json)
      end

      private

      def posts
        Post.with_deleted.where(user_id: user.id)
      end

      def system_message_ids
        Topic
          .with_deleted
          .where(archetype: Archetype.private_message, user_id: ::Discourse::SYSTEM_USER_ID)
          .where.not(subtype: nil)
          .where(id: TopicAllowedUser.where(user_id: user.id).select(:topic_id))
          .where.not(
            id:
              TopicAllowedUser
                .where.not(user_id: [user.id, ::Discourse::SYSTEM_USER_ID])
                .select(:topic_id),
          )
          .where.not(id: TopicAllowedGroup.select(:topic_id))
          .where.not(
            id:
              Post
                .with_deleted
                .where(
                  "posts.user_id IS NULL OR posts.user_id NOT IN (?)",
                  [user.id, ::Discourse::SYSTEM_USER_ID],
                )
                .select(:topic_id),
          )
          .where.not(id: mixed_topics)
          .order(:bumped_at, :id)
          .pluck(:id)
      end

      def export_message_ids
        Topic
          .with_deleted
          .where(archetype: Archetype.private_message, user_id: ::Discourse::SYSTEM_USER_ID)
          .where(id: UserExport.where(user_id: user.id).select(:topic_id))
          .pluck(:id)
      end

      # Topics that haven't always been the member's conversation, as they are now.
      def mixed_topics
        converted = Post.with_deleted.where(action_code: CONVERTED).select(:topic_id)
        # Staff can do it without a note. Then the first post's history has it.
        edits =
          PostRevision.where(post_id: first_posts_scope.select(:id)).where(
            "modifications LIKE '%archetype:%'",
          )
        silent = Post.with_deleted.where(id: edits.select(:post_id)).select(:topic_id)
        moved = MovedPost.where("old_topic_id <> new_topic_id").select(:new_topic_id)
        given = first_posts_scope.where(id: given_post_ids).select(:topic_id)
        [converted, silent, moved, given].map { |ids| Topic.with_deleted.where(id: ids) }
          .reduce(:or)
          .select(:id)
      end

      # Posts that somebody else wrote, and that staff gave to this member. The
      # first change of owner says whose a post was. Merging two accounts notes no
      # change, so what came from there counts as the member's own.
      def given_post_ids
        @given_post_ids ||=
          revisions_with("user_id")
            .order(:post_id, :number)
            .pluck(:post_id, :modifications)
            .select { |_, modifications| modifications.key?("user_id") }
            .uniq(&:first)
            .reject { |_, modifications| modifications["user_id"].first == user.id }
            .map(&:first)
      end

      # Bots have negative numbers. They only tidy up, like copying a linked picture.
      def edited_by_others_ids
        revisions_with("raw")
          .where("user_id > 0")
          .where.not(user_id: user.id)
          .pluck(:post_id, :modifications)
          .filter_map { |post_id, modifications| post_id if modifications.key?("raw") }
      end

      # The database can only search for the name of a field as text, which a post
      # can contain too. So whoever asks has to look into `modifications` as well.
      def revisions_with(field)
        PostRevision.where(post_id: posts.select(:id)).where("modifications LIKE ?", "%#{field}:%")
      end

      def others_posts(with_deleted: false)
        scope = with_deleted ? Post.with_deleted : Post
        scope.where("posts.user_id IS DISTINCT FROM ?", user.id)
      end

      def first_posts_scope
        posts.where(post_number: 1).where(topic_id: Topic.with_deleted.select(:id))
      end

      def official_topic_ids
        @official_topic_ids ||=
          (
            Category.where.not(topic_id: nil).pluck(:topic_id) +
              %i[
                tos_topic_id
                privacy_topic_id
                guidelines_topic_id
                welcome_topic_id
                admin_quick_start_topic_id
              ].filter_map { |name| SiteSetting.get(name) if SiteSetting.has_setting?(name) }
          ).select(&:positive?)
      end

      # Quiet threads first. A run holds on to each thread that it has touched
      # until the end, so the ones where members are writing now come last.
      def in_order_of_activity(rows)
        bumped = Topic.with_deleted.where(id: rows.map(&:first)).pluck(:id, :bumped_at).to_h
        rows.sort_by { |topic_id, id| [bumped[topic_id].to_f, topic_id.to_i, id] }.map(&:last)
      end
    end
  end
end
