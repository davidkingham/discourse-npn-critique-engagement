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
    end
  end
end
