# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # Other members' posts before and after, word for word. Made before a run
    # changes anything, and asked at the end. Covers every thread that the run
    # touches, and counts all posts and topics of the forum.
    #
    # The forum stays open meanwhile, so what's new isn't counted, and a post that
    # its author or a moderator changed in those minutes isn't a mismatch. The run
    # itself only ever acts as the system account.
    class Comparison
      # edits: {post id => the text it should have afterwards}
      def initialize(inventory, edits:)
        @user_id = inventory.user.id
        @member_post_ids = inventory.post_ids
        @edits = edits
        @going_topic_ids = inventory.whole_topic_ids
        @topic_ids =
          Post.with_deleted.where(id: @member_post_ids + edits.keys).distinct.pluck(:topic_id) |
            inventory.other_owned_topic_ids
        @topic_ids -= @going_topic_ids

        @started_at = Time.zone.now
        @last_post_id = Post.with_deleted.maximum(:id).to_i
        @last_topic_id = Topic.with_deleted.maximum(:id).to_i

        @posts = posts(others.where(topic_id: @topic_ids))
        @likes = likes
        @places = places
        @going_posts = others.where(topic_id: @going_topic_ids).count
        @post_total = others.count
        @topic_total = topic_total
      end

      # How many of them their authors or moderators changed during the run.
      attr_reader :changed_meanwhile

      # How many of other members' posts were compared.
      def size
        @posts.size
      end

      # Raises Stop, which undoes everything, if anything doesn't match.
      def verify!
        stop!("posts in total") if others.count != @post_total - @going_posts
        stop!("topics in total") if topic_total != @topic_total - @going_topic_ids.size
        stop!("likes") if likes != @likes

        now = posts(Post.with_deleted.where(id: @posts.keys))
        gone = @posts.keys - now.keys
        stop!("missing posts #{gone.first(5)}") if gone.any?

        changed = @posts.keys.select { |id| expected(id) != now[id] }
        by_people = changed.any? ? changed_by_people(changed) : []
        @changed_meanwhile = by_people.size
        changed -= by_people
        stop!("changed posts #{changed.first(5)}") if changed.any?

        places_now = places
        moved = @places.keys.select { |id| places_now[id] != @places[id] }
        # A new reply moves a thread up, and that is how it should be.
        moved -= Post.where(topic_id: moved).where("id > ?", @last_post_id).pluck(:topic_id)
        stop!("places in the lists #{moved.first(5)}") if moved.any?
      end

      private

      def stop!(what)
        Rails.logger.warn("NPN account closing: undone, because of a mismatch: #{what}")
        raise Stop.new(:mismatch)
      end

      # Posts of everyone but this member, without the ones that the run handed
      # over from them.
      def others
        Post
          .with_deleted
          .where("posts.user_id IS DISTINCT FROM ?", @user_id)
          .where("posts.id <= ?", @last_post_id)
          .where.not(id: @member_post_ids)
      end

      # {post id => [everything around the text, the text and its version]}
      def posts(scope)
        scope
          .pluck(
            :id,
            Arel.sql(
              "md5(concat_ws('|', topic_id, post_number, posts.user_id, post_type, created_at, " \
                "updated_at, last_version_at, deleted_at, hidden, wiki))",
            ),
            Arel.sql("md5(raw) || ':' || version"),
          )
          .to_h { |id, frame, text| [id, [frame, text]] }
      end

      def expected(id)
        frame, text = @posts[id]
        text = "#{Digest::MD5.hexdigest(@edits[id])}:1" if @edits.key?(id)
        [frame, text]
      end

      # Taking a like back leaves its row, so only a row that the run deleted is
      # missing.
      def likes
        PostAction
          .with_deleted
          .where(post_id: @posts.keys)
          .where.not(user_id: @user_id)
          .where(created_at: ..@started_at)
          .order(:id)
          .pluck(:id)
      end

      def places
        Topic.with_deleted.where(id: @topic_ids).pluck(:id, :bumped_at).to_h
      end

      def topic_total
        Topic.with_deleted.where(id: ..@last_topic_id).count
      end

      def changed_by_people(ids)
        ours = [::Discourse::SYSTEM_USER_ID, @user_id]
        scope = Post.with_deleted.where(id: ids)
        edited = scope.where("updated_at > ?", @started_at).where.not(last_editor_id: ours)
        deleted = scope.where("deleted_at > ?", @started_at).where.not(deleted_by_id: ours)
        edited.pluck(:id) | deleted.pluck(:id)
      end
    end
  end
end
