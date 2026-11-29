# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # Tells a critic they were given an award, in words of its own.
  #
  # Awards are reactions, so without this an award arrives exactly like a
  # like: "Sara reacted to your post". An honor that looks like a like is
  # read like one, and nobody goes looking for a feature they never noticed
  # receiving. This swaps that generic notification for one that names the
  # award — the reactions plugin's own notification is suppressed for awards
  # (see ReactionNotificationExtension) so the critic is told once, not twice.
  #
  # It is driven by discourse-reactions' :post_reaction_toggled event and
  # reconciles rather than reacts: after any toggle it looks at what the
  # giver's reaction on the post *is now* and makes the notification match —
  # created when an award is there, updated when it was swapped for another
  # award, removed when it was taken back or replaced by a plain reaction.
  module AwardNotifier
    extend self

    MESSAGE = "npn_critique_engagement.notifications.award"
    TITLE = "npn_critique_engagement.notifications.award_title"

    def enabled?
      SiteSetting.npn_critique_engagement_enabled &&
        SiteSetting.npn_critique_award_notifications_enabled && AwardedCritiques.available?
    end

    def award_values
      SiteSetting.npn_critique_award_reactions.to_s.split("|")
    end

    # Whether an award on this post from this member is ours to announce: a
    # critique in the critique category, written by a real member who is
    # neither the photographer nor the giver. Mirrors what the scorer counts.
    def announces?(post, giver)
      return false if !enabled? || post.nil? || giver.nil?
      return false if post.post_number <= 1 || post.post_type != Post.types[:regular]
      return false if post.user_id.nil? || post.user_id <= 0 || post.user_id == giver.id

      topic = post.topic
      return false if topic.nil? || topic.user_id == post.user_id

      FairRanking.category_ids.include?(topic.category_id)
    end

    # Used by the reactions-plugin patch: true when the generic reaction
    # notification should stand down because this module will speak instead.
    def handles?(reaction_value, post, giver)
      award_values.include?(reaction_value.to_s) && announces?(post, giver)
    end

    def sync(post, giver)
      return if !announces?(post, giver)

      award = current_award(post, giver)
      existing = notifications_for(post, giver)

      if award.nil?
        existing.destroy_all
        return
      end

      return if silenced_by_recipient?(post.user, giver)

      data = {
        message: MESSAGE,
        title: TITLE,
        display_username: giver.username,
        display_name: giver.name,
        topic_title: post.topic.title,
        award: award,
        award_label: label_for(award),
      }

      if (notification = existing.first)
        # Swapped one award for another: correct the wording in place rather
        # than pinging the critic a second time.
        notification.update!(data: data.to_json) if notification.data_hash[:award] != award
      else
        Notification.create!(
          notification_type: Notification.types[:custom],
          user_id: post.user_id,
          topic_id: post.topic_id,
          post_number: post.post_number,
          data: data.to_json,
        )
      end
    end

    # The label a member sees in the award menu, falling back to the badge
    # name (which covers the legacy emoji) and then to the emoji name itself.
    def label_for(award)
      pairs = ->(setting, separator) do
        setting
          .to_s
          .split("|")
          .filter_map do |entry|
            key, value = entry.split(separator, 2)
            [key.to_s.strip, value.to_s.strip] if value.present?
          end
          .to_h
      end

      pairs.call(SiteSetting.npn_critique_award_menu, ":")[award] ||
        pairs.call(SiteSetting.npn_critique_award_badge_map, "=")[award] ||
        award.delete_prefix("award-").tr("-_", " ").capitalize
    end

    private

    def current_award(post, giver)
      DB.query_single(<<~SQL, post_id: post.id, user_id: giver.id, awards: award_values).first
        SELECT rr.reaction_value
        FROM discourse_reactions_reaction_users ru
        JOIN discourse_reactions_reactions rr ON rr.id = ru.reaction_id
        WHERE ru.post_id = :post_id
          AND ru.user_id = :user_id
          AND rr.reaction_value IN (:awards)
        LIMIT 1
      SQL
    end

    def notifications_for(post, giver)
      Notification
        .where(
          notification_type: Notification.types[:custom],
          user_id: post.user_id,
          topic_id: post.topic_id,
          post_number: post.post_number,
        )
        .where("data::json ->> 'message' = ?", MESSAGE)
        .where("data::json ->> 'display_username' = ?", giver.username)
    end

    # A member who has muted or ignored the giver hears nothing from them,
    # honors included.
    def silenced_by_recipient?(recipient, giver)
      return true if recipient.nil?

      MutedUser.exists?(user_id: recipient.id, muted_user_id: giver.id) ||
        IgnoredUser.exists?(user_id: recipient.id, ignored_user_id: giver.id)
    end
  end

  # Prepended to DiscourseReactions::ReactionNotification. When an award is
  # given to a critique, AwardNotifier sends the notification that names it,
  # so the generic "reacted to your post" one is skipped.
  module ReactionNotificationExtension
    def create
      return if AwardNotifier.handles?(@reaction&.reaction_value, @post, @user)
      super
    end
  end
end
