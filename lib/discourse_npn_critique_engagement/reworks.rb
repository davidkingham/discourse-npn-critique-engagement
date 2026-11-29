# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # Reworked images: the photographer posted an updated image in their own
  # thread after someone else critiqued it. That loop — critique in, revised
  # photo out — is the most on-mission thing the community produces, and it
  # is invisible to every surface keyed on topic creation date: the topic is
  # old news by the time the rework lands. This finds those threads so the
  # dashboard can show them and the pick queue can include them.
  module Reworks
    extend self

    # {topic_id => {reworked_at:, post_number:}} — topics whose author posted
    # an image reply at or after the cutoff, with at least one earlier reply
    # from someone else (an image reposted before any critique isn't a
    # rework). The newest qualifying post wins, so the link lands on the
    # latest version.
    def since(category_ids, cutoff)
      return {} if category_ids.blank?

      rows = DB.query(<<~SQL, category_ids: category_ids, cutoff: cutoff)
        SELECT p.topic_id,
               MAX(p.created_at) AS reworked_at,
               (ARRAY_AGG(p.post_number ORDER BY p.created_at DESC))[1] AS post_number
        FROM posts p
        JOIN topics t ON t.id = p.topic_id
        WHERE t.category_id IN (:category_ids)
          AND t.archetype = 'regular'
          AND t.deleted_at IS NULL
          AND t.visible
          AND t.user_id > 0
          AND p.user_id = t.user_id
          AND p.post_number > 1
          AND p.deleted_at IS NULL
          AND p.post_type = 1
          AND p.image_upload_id IS NOT NULL
          AND p.created_at >= :cutoff
          AND EXISTS (
            SELECT 1
            FROM posts r
            WHERE r.topic_id = p.topic_id
              AND r.post_number > 1
              AND r.deleted_at IS NULL
              AND r.post_type = 1
              AND r.user_id > 0
              AND r.user_id <> t.user_id
              AND r.created_at < p.created_at
          )
        GROUP BY p.topic_id
      SQL

      rows.to_h do |row|
        [row.topic_id, { reworked_at: row.reworked_at, post_number: row.post_number }]
      end
    end

    # The topic custom field discourse-npn-revised-critique keeps its
    # revision count in. Read by name so this plugin works without it.
    REVISION_COUNT_FIELD = "npn_revision_count"

    # Whether the photographer should be asked which critique helped them:
    # they are looking at their own critique topic, they have reworked the
    # image after hearing from someone else, and they have not yet given the
    # award only they can give to anyone in the thread. Once they have, the
    # question has been answered and is never asked again.
    def ask_who_helped?(topic, user)
      return false if topic.nil? || user.nil? || topic.user_id != user.id
      return false if topic.archived || topic.closed
      return false if owner_awards.empty? || !AwardedCritiques.available?
      return false if !FairRanking.category_ids.include?(topic.category_id)

      reworked?(topic) && !thanked?(topic, user)
    end

    # A rework is either a revision shared through the revised-critique flow
    # (which edits the first post, so it leaves no reply to find) or an image
    # the photographer posted in their own thread after someone else replied.
    def reworked?(topic)
      return false if !critiqued?(topic)
      return true if topic.custom_fields[REVISION_COUNT_FIELD].to_i > 0

      DB.query_single(<<~SQL, topic_id: topic.id, user_id: topic.user_id).present?
        SELECT 1
        FROM posts p
        WHERE p.topic_id = :topic_id
          AND p.user_id = :user_id
          AND p.post_number > 1
          AND p.deleted_at IS NULL
          AND p.post_type = 1
          AND p.image_upload_id IS NOT NULL
          AND EXISTS (
            SELECT 1
            FROM posts r
            WHERE r.topic_id = p.topic_id
              AND r.post_number > 1
              AND r.deleted_at IS NULL
              AND r.post_type = 1
              AND r.user_id > 0
              AND r.user_id <> :user_id
              AND r.created_at < p.created_at
          )
        LIMIT 1
      SQL
    end

    def thanked?(topic, user)
      DB.query_single(<<~SQL, topic_id: topic.id, user_id: user.id, awards: owner_awards).present?
        SELECT 1
        FROM discourse_reactions_reaction_users ru
        JOIN discourse_reactions_reactions rr ON rr.id = ru.reaction_id
        JOIN posts p ON p.id = rr.post_id
        WHERE p.topic_id = :topic_id
          AND ru.user_id = :user_id
          AND rr.reaction_value IN (:awards)
        LIMIT 1
      SQL
    end

    private

    def critiqued?(topic)
      topic
        .posts
        .where("post_number > 1 AND post_type = ? AND user_id > 0", Post.types[:regular])
        .where.not(user_id: topic.user_id)
        .exists?
    end

    def owner_awards
      SiteSetting.npn_critique_owner_only_awards.to_s.split("|")
    end
  end
end
