# frozen_string_literal: true

# name: discourse-npn-critique-engagement
# about: Critique engagement scoring, recognition, and moderation tools for Nature Photographers Network.
# version: 0.1.0
# authors: David Kingham
# url: https://github.com/davidkingham/discourse-npn-critique-engagement
# license: MIT

enabled_site_setting :npn_critique_engagement_enabled

register_asset "stylesheets/npn-critique-engagement.scss"

register_svg_icon "medal"
register_svg_icon "award"
register_svg_icon "trophy"
register_svg_icon "ranking-star"
register_svg_icon "arrow-trend-up"
register_svg_icon "arrow-trend-down"
register_svg_icon "hand-holding-heart"
register_svg_icon "handshake"
register_svg_icon "circle-pause"
register_svg_icon "eye"
register_svg_icon "moon"
register_svg_icon "seedling"
register_svg_icon "star"
register_svg_icon "image"
register_svg_icon "arrow-rotate-left"
register_svg_icon "xmark"
register_svg_icon "chevron-left"
register_svg_icon "chevron-right"
register_svg_icon "chevron-up"
register_svg_icon "chevron-down"
register_svg_icon "check"
register_svg_icon "user-xmark"

module ::DiscourseNpnCritiqueEngagement
  PLUGIN_NAME = "discourse-npn-critique-engagement"

  # Widths the feed's three layouts ask for, at 1x and 2x. Registered with
  # core so thumbnail generation doesn't depend on a theme component, and so
  # every list item carries real dimensions for the box we reserve.
  THUMBNAIL_SIZES = [[400, 400], [800, 800], [1200, 1200], [2400, 2400]].freeze
end

require_relative "lib/discourse_npn_critique_engagement/engine"

after_initialize do
  require_relative "lib/discourse_npn_critique_engagement/has_tier"
  require_relative "lib/discourse_npn_critique_engagement/formula"
  require_relative "lib/discourse_npn_critique_engagement/scorer"
  require_relative "lib/discourse_npn_critique_engagement/fair_ranking"
  require_relative "lib/discourse_npn_critique_engagement/topic_query_extension"
  require_relative "lib/discourse_npn_critique_engagement/feed"
  require_relative "lib/discourse_npn_critique_engagement/current_homepage_override"
  require_relative "lib/discourse_npn_critique_engagement/discussion_prompt"
  require_relative "lib/discourse_npn_critique_engagement/reach_metrics"
  require_relative "lib/discourse_npn_critique_engagement/badges"
  require_relative "lib/discourse_npn_critique_engagement/recognition"
  require_relative "lib/discourse_npn_critique_engagement/awarded_critiques"
  require_relative "lib/discourse_npn_critique_engagement/award_notifier"
  require_relative "lib/discourse_npn_critique_engagement/genre_tags"
  require_relative "lib/discourse_npn_critique_engagement/pick_week"
  require_relative "lib/discourse_npn_critique_engagement/editors_pick"
  require_relative "lib/discourse_npn_critique_engagement/year_end"
  require_relative "lib/discourse_npn_critique_engagement/editors_picks_gallery"
  require_relative "lib/discourse_npn_critique_engagement/reworks"
  require_relative "lib/discourse_npn_critique_engagement/topics_controller_extension"
  require_relative "lib/discourse_npn_critique_engagement/monthly_recognition"
  require_relative "lib/discourse_npn_critique_engagement/account_closing"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/progress"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/inventory"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/excerpts"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/others_posts"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/ownership"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/preview"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/comparison"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/traces"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/files"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/follow_up"
  require_relative "lib/discourse_npn_critique_engagement/account_closing/closer"
  require_relative "app/models/discourse_npn_critique_engagement/score"
  require_relative "app/models/discourse_npn_critique_engagement/monthly_snapshot"
  require_relative "app/models/discourse_npn_critique_engagement/outreach_log"
  require_relative "app/models/discourse_npn_critique_engagement/outreach_claim"
  require_relative "app/models/discourse_npn_critique_engagement/outreach_exclusion"
  require_relative "app/models/discourse_npn_critique_engagement/pending_pick"
  require_relative "app/models/discourse_npn_critique_engagement/year_end_entry"
  require_relative "app/models/discourse_npn_critique_engagement/year_end_status"
  require_relative "app/models/discourse_npn_critique_engagement/year_end_place"
  require_relative "app/models/discourse_npn_critique_engagement/year_end_gallery"
  require_relative "app/models/discourse_npn_critique_engagement/account_closure"
  require_relative "app/serializers/discourse_npn_critique_engagement/leaderboard_entry_serializer"
  require_relative "app/serializers/discourse_npn_critique_engagement/impact_row_serializer"
  require_relative "app/serializers/discourse_npn_critique_engagement/snapshot_row_serializer"
  require_relative "app/serializers/discourse_npn_critique_engagement/outreach_log_serializer"
  require_relative "app/serializers/discourse_npn_critique_engagement/report_row_serializer"
  require_relative "app/controllers/discourse_npn_critique_engagement/leaderboards_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/impact_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/editors_picks_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/moderate_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/year_end_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/editors_picks_gallery_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/fair_feed_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/admin/reports_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/admin/outreach_controller"
  require_relative "app/controllers/discourse_npn_critique_engagement/admin/account_closures_controller"
  require_relative "app/jobs/regular/npn_close_account"
  require_relative "app/jobs/regular/npn_finish_account_closure"
  require_relative "app/jobs/regular/npn_index_emptied_threads"
  require_relative "app/jobs/regular/npn_editors_picks_copies"
  require_relative "app/jobs/regular/npn_finalize_editors_pick"
  require_relative "app/jobs/regular/npn_year_end_notify_winners"
  require_relative "app/jobs/scheduled/npn_critique_scores_refresh"
  require_relative "app/jobs/scheduled/npn_finish_account_closures"
  require_relative "app/jobs/scheduled/npn_discussion_prompt"

  add_admin_route "npn_critique_engagement.title",
                  "discourse-npn-critique-engagement",
                  use_new_show_route: true

  add_to_serializer(
    :site,
    :npn_editors_picks_announcement,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && npn_editors_picks_announcement.present?
    end,
  ) do
    @npn_editors_picks_announcement ||=
      DiscourseNpnCritiqueEngagement::EditorsPicksGallery.announcement
  end

  # Staff surface: tier and score on the user card, anywhere on the forum.
  # Negative signals never leave staff view.
  add_to_serializer(
    :user_card,
    :npn_critique_engagement,
    include_condition: -> { SiteSetting.npn_critique_engagement_enabled && scope.is_staff? },
  ) do
    row = DiscourseNpnCritiqueEngagement::Score.current_for(object)
    row && { score: row.score.round, tier: row.tier }
  end

  # Both chips are asked for twice per object — once by include_condition and
  # once for the value — and a topic page serializes them for every post, so
  # each lookup is memoized rather than repeated.
  add_to_class(:post_serializer, :npn_critique_level) do
    if !defined?(@npn_critique_level)
      @npn_critique_level = DiscourseNpnCritiqueEngagement::Recognition.level_for(object.user_id)
    end
    @npn_critique_level
  end

  add_to_class(:post_serializer, :npn_critique_given) do
    if !defined?(@npn_critique_given)
      @npn_critique_given =
        DiscourseNpnCritiqueEngagement::Recognition.given_count_for(object.user_id)
    end
    @npn_critique_given
  end

  add_to_class(:user_card_serializer, :npn_critique_level) do
    if !defined?(@npn_critique_level)
      @npn_critique_level = DiscourseNpnCritiqueEngagement::Recognition.level_for(object.id)
    end
    @npn_critique_level
  end

  add_to_class(:user_card_serializer, :npn_critique_given) do
    if !defined?(@npn_critique_given)
      @npn_critique_given = DiscourseNpnCritiqueEngagement::Recognition.given_count_for(object.id)
    end
    @npn_critique_given
  end

  # Public recognition chips: positive signals only, rendered next to poster
  # names and on the user card. Backed by a cache so the post serializer's
  # hot path stays a hash lookup.
  add_to_serializer(
    :post,
    :npn_critique_recognition,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && SiteSetting.npn_critique_chips_enabled &&
        npn_critique_level.present?
    end,
  ) { npn_critique_level }

  add_to_serializer(
    :user_card,
    :npn_critique_recognition,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && SiteSetting.npn_critique_chips_enabled &&
        npn_critique_level.present?
    end,
  ) { npn_critique_level }

  # The public give-and-take count: threads critiqued in the rolling window,
  # next to poster names and on the user card. A count with no denominator —
  # below the floor it simply doesn't appear, so it can never mark a member
  # as a taker — and banded rather than exact, so it can't be divided into a
  # member's publicly countable topics to recover the ratio it replaced.
  add_to_serializer(
    :post,
    :npn_critique_given_recently,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && SiteSetting.npn_critique_given_chip_enabled &&
        npn_critique_given.present?
    end,
  ) { npn_critique_given }

  add_to_serializer(
    :user_card,
    :npn_critique_given_recently,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && SiteSetting.npn_critique_given_chip_enabled &&
        npn_critique_given.present?
    end,
  ) { npn_critique_given }

  # Sending the member a PM completes an outreach claim on its own — the
  # moderator shouldn't also have to log the contact by hand.
  on(:topic_created) do |topic, _opts, user|
    DiscourseNpnCritiqueEngagement::OutreachClaim.complete_from_pm(topic, user)
  end

  # An award is a reaction underneath; tell the critic about it as an award.
  # discourse-reactions fires this after every toggle, add or remove.
  on(:post_reaction_toggled) do |post, user, _previous_reaction_value|
    DiscourseNpnCritiqueEngagement::AwardNotifier.sync(post, user)
  end

  # The recognition cache derives from these settings, so changing them must
  # invalidate it (score runs handle the rest). npn_critique_chips_enabled and
  # npn_critique_given_chip_enabled are deliberately absent: the serializers
  # gate on those directly, so the cached data does not depend on them.
  on(:site_setting_changed) do |name, _old_value, _new_value|
    if %i[
         npn_critique_chip_min_tier
         npn_critique_pillar_badge_name
         npn_critique_engagement_enabled
         npn_critique_rising_enabled
         npn_critique_given_chip_min_count
       ].include?(name)
      DiscourseNpnCritiqueEngagement::Recognition.rebuild!
    end
  end

  # "Which critique helped you get there?" — true only for the photographer
  # on their own reworked critique topic, and only until they have answered
  # by giving the award that is theirs alone. The client renders the prompt.
  add_to_serializer(
    :topic_view,
    :npn_critique_rework_prompt,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled &&
        SiteSetting.npn_critique_rework_prompt_enabled && scope.user.present? &&
        DiscourseNpnCritiqueEngagement::Reworks.ask_who_helped?(object.topic, scope.user)
    end,
  ) { true }

  # The yearly announcement topics point members to that year's page in the
  # Editors' Picks gallery.
  add_to_class(:topic_view_serializer, :npn_editors_picks_gallery_year) do
    if !defined?(@npn_editors_picks_gallery_year)
      @npn_editors_picks_gallery_year =
        DiscourseNpnCritiqueEngagement::EditorsPicksGallery.year_for_topic(object.topic.id)
    end
    @npn_editors_picks_gallery_year
  end

  add_to_serializer(
    :topic_view,
    :npn_editors_picks_year,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && npn_editors_picks_gallery_year.present?
    end,
  ) { npn_editors_picks_gallery_year }

  # Composer nudge data: only present when the member is past grace and below
  # the healthy give-and-take ratio in the rolling window. The client decides
  # when (and how often) to show the banner.
  add_to_serializer(
    :current_user,
    :npn_critique_nudge,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && SiteSetting.npn_critique_nudge_enabled
    end,
  ) do
    row = DiscourseNpnCritiqueEngagement::Score.current_for(object)
    { created_topics: row.created_topics, topics_replied: row.topics_replied } if row&.nudge_worthy?
  end

  # Core only serializes `excerpt` on a topic list for pinned topics, or when
  # a site-wide setting or theme modifier turns it on. The conversation lane
  # is text rows — an excerpt is most of what makes one worth reading — so
  # the feed carries its own. `topics.excerpt` is a stored column, so this
  # costs nothing beyond the bytes.
  add_to_serializer(
    :topic_list_item,
    :npn_excerpt,
    include_condition: -> do
      SiteSetting.npn_critique_engagement_enabled && SiteSetting.npn_fair_feed_enabled &&
        object.excerpt.present?
    end,
  ) { object.excerpt }

  # `order:fair` — the equity ordering, as a first-class sort. Registering it
  # here rather than building a bespoke list means /filter?q=... order:fair is
  # linkable and paginated, and the same expression can back the category
  # sort dropdown and the homepage feed. An unrecognized order: key falls
  # through to the custom filter registry in TopicsFilter#order_by.
  add_filter_custom_filter("order:fair") do |scope, direction, _guardian|
    DiscourseNpnCritiqueEngagement::FairRanking.order_fair(scope, direction)
  end

  # The same ordering for TopicQuery-backed lists, so a category whose
  # sort_order is "fair" (and /latest?order=fair) honours it too.
  register_modifier(
    :topic_query_apply_ordering_result,
  ) do |result, order_option, sort_dir, _opts, _tq|
    if order_option.to_s == "fair"
      DiscourseNpnCritiqueEngagement::FairRanking.order_fair(result, sort_dir)
    end
  end

  # Autocomplete tip on the /filter input.
  register_modifier(:topics_filter_options) do |options, _guardian|
    options << {
      name: "order:fair",
      description: I18n.t("npn_critique_engagement.filter_tips.order_fair"),
    }
    options
  end

  reloadable_patch do
    TopicQuery.prepend(DiscourseNpnCritiqueEngagement::TopicQueryExtension)
    TopicsController.prepend(DiscourseNpnCritiqueEngagement::TopicsControllerExtension)
    # Both the controller (crawler/SEO checks) and the helper (the homepage
    # meta tag the client routes on) define #current_homepage; override both so
    # the feed can outrank a member's homepage preference.
    ApplicationController.prepend(DiscourseNpnCritiqueEngagement::CurrentHomepageOverride)
    ApplicationHelper.prepend(DiscourseNpnCritiqueEngagement::CurrentHomepageOverride)
    # Awards get their own notification (AwardNotifier), so the reactions
    # plugin's generic one stands down for them. Skipped cleanly when
    # discourse-reactions is not installed.
    if defined?(DiscourseReactions::ReactionNotification)
      DiscourseReactions::ReactionNotification.prepend(
        DiscourseNpnCritiqueEngagement::ReactionNotificationExtension,
      )
    end
  end

  # Take over "/" for the composed homepage. Logged-in members only unless
  # the setting says otherwise: anonymous visitors keep Latest, which is the
  # crawlable surface. A member who sets their own homepage preference
  # overrides this anyway — core handles that.
  # apply_modifier forwards its extra arguments positionally, so HomepageHelper's
  # `request:`/`current_user:` arrive as a single hash rather than as keywords.
  register_modifier(:custom_homepage_enabled) do |enabled, args|
    enabled || DiscourseNpnCritiqueEngagement::Feed.visible_to?(args[:current_user])
  end

  # Thumbnails for the feed's layouts. Registering the sizes here rather than
  # relying on a theme component is what lets every lane reserve the right
  # box before an image loads: core serializes real width/height per size on
  # every topic list item.
  DiscourseNpnCritiqueEngagement::THUMBNAIL_SIZES.each do |size|
    register_topic_thumbnail_size(size)
  end

  Discourse::Application.routes.append { mount ::DiscourseNpnCritiqueEngagement::Engine, at: "/" }
end
