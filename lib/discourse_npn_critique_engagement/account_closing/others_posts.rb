# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # Other members' posts that quote the leaving member or show their
    # photographs, and, in the member's own threads, pictures that somebody else
    # uploaded: an edited version is a new file, and only a person can tell. An
    # administrator looks at them and ticks what should be taken out. Only reads.
    class OthersPosts
      # A post and what is in it. `places` can be empty: the post uses a
      # photograph in a way that can't be taken out from here.
      # An old version of a post that quotes the member is one more place, after
      # those in the text.
      Entry =
        Struct.new(:post, :topic, :excerpts, :photographs, :old_version, keyword_init: true) do
          def places
            @places ||= excerpts.places + [old_version].compact
          end

          def without(indexes)
            excerpts.without(indexes)
          end

          def key(index)
            "#{post.id}-#{index}"
          end

          # The files behind the ticked pictures.
          def sha1s(keys)
            places.each_with_index.filter_map { |place, i| place.sha1 if keys.include?(key(i)) }
          end

          # Whether the post shows one of the member's photographs that no place in its
          # text has, not even a quote.
          def photograph_out_of_reach?
            return false if photographs.empty?
            (photographs - excerpts.places.flat_map { |p| Excerpts.sha1s_in(p.text) }).any?
          end
        end

      def initialize(inventory)
        @inventory = inventory
        @user = inventory.user
      end

      def entries
        @entries ||=
          begin
            posts = others.where(id: candidate_ids).order(:topic_id, :post_number).to_a
            topics = Topic.with_deleted.where(id: posts.map(&:topic_id)).index_by(&:id)
            posts.filter_map do |post|
              files = files_by_post[post.id] || {}
              photographs, pictures = files.keys.partition { |sha1| files[sha1] }
              excerpts =
                Excerpts.new(
                  post.raw,
                  usernames: usernames,
                  post_addresses: post_addresses,
                  photographs: photographs,
                  pictures: thread_ids.include?(post.topic_id) ? pictures : [],
                )
              old_version = old_versions[post.id] if excerpts.places.none? { |p| p.kind == "quote" }
              next if excerpts.places.empty? && photographs.empty? && old_version.nil?

              Entry.new(
                post: post,
                topic: topics[post.topic_id],
                excerpts: excerpts,
                photographs: photographs.reject { |sha1| photographs.include?(video_of[sha1]) },
                old_version: old_version,
              )
            end
          end
      end

      # {post => text} for the ticked keys. A key that isn't there means that the
      # page showed something else.
      def texts_without(keys)
        chosen = keys.to_set
        known = Set.new
        texts =
          entries.filter_map do |entry|
            indexes =
              entry.places.each_index.select do |index|
                key = entry.key(index)
                known << key
                chosen.include?(key)
              end
            [entry, indexes] if indexes.any?
          end
        raise Stop.new(:changed) if !chosen.subset?(known)

        texts.to_h { |entry, indexes| [entry, entry.without(indexes)] }
      end

      def digest
        Digest::SHA256.hexdigest(
          entries.map { |entry| [entry.post.id, entry.post.raw, entry.places.map(&:to_a)] }.to_json,
        )
      end

      # Posts that link to or name the member, or quote them. Their HTML shows the
      # member's picture, or a card with the old title, until it's made again.
      def ids_to_rebuild
        gone = @inventory.post_ids
        topic_ids = @inventory.thread_ids + @inventory.whole_topic_ids
        ids = QuotedPost.where(quoted_post_id: gone).pluck(:post_id)
        ids |=
          TopicLink
            .where(link_topic_id: topic_ids)
            .or(TopicLink.where(link_post_id: gone))
            .pluck(:post_id)
        ids |= others.where("posts.cooked ILIKE ANY (ARRAY[?])", links_to_profile).pluck(:id)
        ids |= entries.map { |entry| entry.post.id }
        others.where(id: ids.compact, deleted_at: nil).pluck(:id)
      end

      private

      def others
        Post
          .with_deleted
          .where("posts.user_id IS DISTINCT FROM ?", @user.id)
          .where.not(topic_id: @inventory.whole_topic_ids)
      end

      def candidate_ids
        files_by_post.keys | QuotedPost.where(quoted_post_id: @inventory.post_ids).pluck(:post_id) |
          others.where("posts.raw ILIKE ANY (ARRAY[?])", quotes_by_name).pluck(:id) |
          old_versions.keys
      end

      # {post id => Place}. Taking it out deletes the post's old versions.
      def old_versions
        @old_versions ||=
          PostRevision
            .where(post_id: others.select(:id))
            .where("modifications ILIKE ANY (ARRAY[?])", quotes_by_name)
            .order(:post_id, :number)
            .each_with_object({}) do |revision, found|
              texts = Array(revision.modifications["raw"]).compact
              quote =
                texts
                  .lazy
                  .filter_map do |raw|
                    Excerpts
                      .new(raw, usernames: usernames, post_addresses: post_addresses)
                      .places
                      .first
                  end
                  .first
              next if quote.nil?
              found[revision.post_id] ||= Excerpts::Place.new(
                kind: "old_version",
                from: 0,
                to: 0,
                text: quote.text,
              )
            end
      end

      # Finds the ones that were typed by hand too, and have no post to point to.
      def quotes_by_name
        usernames.flat_map do |name|
          name = Post.sanitize_sql_like(name)
          ["%[quote=_#{name}%", "%[quote=#{name}%", "%[quote=%username:#{name}%"]
        end
      end

      def links_to_profile
        usernames.map { |name| "%/u/#{Post.sanitize_sql_like(User.normalize_username(name))}\"%" }
      end

      # {post id => {sha1 => is it the member's own?}}
      def files_by_post
        @files_by_post ||=
          begin
            references =
              UploadReference
                .where(target_type: "Post")
                .joins(:upload)
                .joins("JOIN posts ON posts.id = upload_references.target_id")
                .where("posts.user_id IS DISTINCT FROM ?", @user.id)
                .where.not(posts: { topic_id: @inventory.whole_topic_ids })
            references =
              references.where(uploads: { user_id: @user.id }).or(
                references.where(posts: { topic_id: @inventory.thread_ids }),
              )
            references
              .pluck(:target_id, "uploads.user_id", "uploads.sha1")
              .each_with_object({}) do |(post_id, owner_id, sha1), found|
                (found[post_id] ||= {})[sha1] = owner_id == @user.id
              end
          end
      end

      # {sha1 of a picture => sha1 of the video it's from}. Discourse makes one for each
      # video and names it after the video's file. It comes and goes with the video.
      def video_of
        @video_of ||=
          Upload
            .where(user_id: @user.id)
            .where("original_filename ~ '^[0-9a-f]{40}[.]'")
            .pluck(:sha1, :original_filename)
            .to_h { |sha1, name| [sha1, name.first(Upload::SHA1_LENGTH)] }
      end

      def thread_ids
        @thread_ids ||= @inventory.thread_ids.to_set
      end

      def usernames
        @usernames ||= AccountClosing.usernames(@user)
      end

      def post_addresses
        @post_addresses ||=
          Post.with_deleted.where(id: @inventory.post_ids).pluck(:topic_id, :post_number).to_set
      end
    end
  end
end
