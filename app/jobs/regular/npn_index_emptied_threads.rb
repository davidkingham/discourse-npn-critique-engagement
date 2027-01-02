# frozen_string_literal: true

module Jobs
  # The search finds a post by the title of its thread too. This takes the old
  # titles of emptied threads out of it, without waiting for Discourse's own round.
  class NpnIndexEmptiedThreads < ::Jobs::Base
    def execute(args)
      Topic
        .where(id: args[:topic_ids])
        .find_each { |topic| SearchIndexer.index(topic, force: true) }
      Post
        .where(topic_id: args[:topic_ids])
        .find_each { |post| SearchIndexer.index(post, force: true) }

      # Discourse doesn't index deleted threads, and clears them out later.
      deleted = Topic.only_deleted.where(id: args[:topic_ids]).pluck(:id)
      posts = Post.with_deleted.where(topic_id: deleted)
      TopicSearchData.where(topic_id: deleted).delete_all
      PostSearchData.where(post_id: posts.select(:id)).delete_all
    end
  end
end
