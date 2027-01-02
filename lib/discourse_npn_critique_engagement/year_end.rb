# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # The year-end Editors' Picks: each award category's weekly picks for the
  # year, the shortlists its moderators build from them, and the winners
  # topic built from the final places.
  #
  # A "year" is the pick year, not the calendar year: by default the 2026
  # year runs Dec 15, 2025 through Dec 14, 2026, so the winners can be chosen
  # in the second half of December. Picks count by when the image was posted,
  # the same rule the old filter links used.
  module YearEnd
    extend self

    ZONE = PickWeek::ZONE
    PLACES = { 1 => "First Place", 2 => "Second Place", 3 => "Third Place" }.freeze

    # rules: one or more [include_tags, exclude_tags] pairs. A topic belongs
    # to the category when it matches any one of them.
    AwardCategory =
      Struct.new(:key, :label, :rules, :group_name, keyword_init: true) do
        # The tag that says what the category is about. A pick whose moderator
        # declared a different genre was made for another category's slot,
        # so it stays out of this one's list.
        def base_tag
          rules.first&.first&.first
        end

        def matches?(tag_names)
          rules.any? do |include_tags, exclude_tags|
            include_tags.all? { |tag| tag_names.include?(tag) } &&
              exclude_tags.none? { |tag| tag_names.include?(tag) }
          end
        end

        def as_json(*)
          { key: key, label: label }
        end
      end

    # Parsed from npn_year_end_categories. Each entry is
    # key:Label:tags:Group, where tags is a comma list and a leading minus
    # excludes a tag ("landscape,-intimate"). Separate alternatives with a
    # semicolon: "landscape,-intimate;landscape,grand" is Grand Landscape,
    # landscapes not tagged intimate plus any tagged grand. The group is who
    # may edit the list; leave it blank to let any moderator edit.
    def categories
      SiteSetting
        .npn_year_end_categories
        .to_s
        .split("|")
        .filter_map do |entry|
          key, label, tags, group_name = entry.split(":", 4).map { |part| part.to_s.strip }
          next if key.blank? || tags.blank?

          rules =
            tags
              .split(";")
              .map do |alternative|
                tag_list = alternative.split(",").map(&:strip).reject(&:blank?)
                [
                  tag_list.reject { |tag| tag.start_with?("-") },
                  tag_list.select { |tag| tag.start_with?("-") }.map { |tag| tag[1..] },
                ]
              end
              .select { |include_tags, _| include_tags.any? }
          next if rules.empty?

          AwardCategory.new(
            key: key,
            label: label.presence || key,
            rules: rules,
            group_name: group_name.presence,
          )
        end
    end

    def category(key)
      categories.find { |category| category.key == key }
    end

    # The pick year the shortlists are probably about: through the winter
    # it's still last year's awards being worked on.
    def default_year
      (Time.find_zone!(ZONE).today - 75.days).year
    end

    def window(year)
      month, day = window_start_month_day
      zone = Time.find_zone!(ZONE)
      start = zone.local(year - 1, month, day)
      start...zone.local(year, month, day)
    end

    def can_edit?(user, category)
      return false if user.nil? || !user.staff?
      return true if user.admin?
      return true if category.group_name.blank?

      group = Group.find_by(name: category.group_name)
      # A group that doesn't exist, or that nobody is in yet, can't be the
      # thing that locks the category's own moderators out.
      return true if group.nil? || !GroupUser.exists?(group_id: group.id)

      GroupUser.exists?(group_id: group.id, user_id: user.id)
    end

    # Every weekly pick that belongs on a category's list for the year.
    def picks(year, category)
      picks_by_category(year, [category])[category.key] || []
    end

    # {category key => [topics]} for the given categories, newest first.
    def picks_by_category(year, cats = categories)
      topics = year_topics(year)
      declared = declared_genres(topics.map(&:id))
      non_genre = GenreTags.non_genre_tags
      filter = SiteSetting.npn_year_end_filter_by_picker
      picked_by = filter ? picker_ids(topics.map(&:id)) : {}
      admin_ids = filter ? ::User.where(admin: true).pluck(:id).to_set : Set.new
      members_by_group = filter ? group_members(categories.map(&:group_name)) : {}
      add_former_moderators(members_by_group, categories) if filter
      category_moderator_ids = members_by_group.values.reduce(Set.new, :|)
      moderated = moderated_categories(categories, members_by_group)

      cats.to_h do |cat|
        members = members_by_group[cat.group_name]
        [
          cat.key,
          topics.select do |topic|
            tag_names = topic.tags.map(&:name)
            next false if !cat.matches?(tag_names)
            picker_id = picked_by[topic.id]
            if other_category_pick?(picker_id, members, category_moderator_ids, admin_ids) &&
                 Array(moderated[picker_id]).any? { |own| own.matches?(tag_names) }
              next false
            end

            genre = declared[topic.id]
            genre.blank? || non_genre.include?(cat.base_tag) || genre == cat.base_tag
          end,
        ]
      end
    end

    # A pick made by another category's moderator belongs to that category,
    # so an image the bird moderators picked doesn't also turn up for the
    # landscape moderators just because it carries a landscape tag. Picks by
    # this category's moderators, by admins, by people who moderate no
    # category now (former moderators), or with no record of who made them
    # stay. Categories with no moderator group (Black and White) take every
    # pick. picks_by_category only drops it when it also fits one of the
    # picker's own categories, so no pick ends up on nobody's list.
    def other_category_pick?(picker_id, members, category_moderator_ids, admin_ids)
      return false if members.nil? || picker_id.nil?
      return false if members.include?(picker_id) || admin_ids.include?(picker_id)
      category_moderator_ids.include?(picker_id)
    end

    # Former moderators are in no group now, so without this their picks
    # would turn up in every category their tags fit. The setting names the
    # category each one picked for (username:category key).
    def add_former_moderators(members_by_group, cats)
      by_key = cats.index_by(&:key)
      pairs =
        SiteSetting
          .npn_year_end_former_moderators
          .to_s
          .split("|")
          .filter_map do |entry|
            username, key = entry.split(":", 2).map(&:strip)
            cat = by_key[key]
            [username.downcase, cat] if username.present? && cat&.group_name.present?
          end
      return if pairs.empty?

      ids = ::User.where(username_lower: pairs.map(&:first)).pluck(:username_lower, :id).to_h
      pairs.each do |username, cat|
        id = ids[username]
        (members_by_group[cat.group_name] ||= Set.new) << id if id
      end
    end

    # {user id => [AwardCategory]} for the categories each moderator covers.
    def moderated_categories(cats, members_by_group)
      cats.each_with_object({}) do |cat, result|
        Array(members_by_group[cat.group_name]).each { |id| (result[id] ||= []) << cat }
      end
    end

    # {group name => Set of user ids} for the groups that exist and have
    # members.
    def group_members(group_names)
      names = group_names.compact_blank.uniq
      return {} if names.empty?

      groups = ::Group.where(name: names).pluck(:id, :name).to_h
      ::GroupUser
        .where(group_id: groups.keys)
        .pluck(:group_id, :user_id)
        .each_with_object({}) do |(group_id, user_id), result|
          (result[groups[group_id]] ||= Set.new) << user_id
        end
    end

    # {topic_id => user_id} of the moderator who made each pick: the author
    # of the pick note for picks made through the review queue, otherwise
    # whoever first added the pick tag, from the first post's edit history.
    def picker_ids(topic_ids)
      return {} if topic_ids.blank?

      result =
        Post
          .where(topic_id: topic_ids, action_code: EditorsPick::ACTION_CODE, deleted_at: nil)
          .order(:created_at)
          .pluck(:topic_id, :user_id)
          .reverse
          .to_h

      missing = topic_ids - result.keys
      return result if missing.empty?

      first_posts = Post.where(topic_id: missing, post_number: 1).pluck(:id, :topic_id).to_h
      pick_tag = GenreTags.pick_tag
      ::PostRevision
        .where(post_id: first_posts.keys)
        .order(:post_id, :number)
        .each do |revision|
          topic_id = first_posts[revision.post_id]
          next if result.key?(topic_id)

          before, after = revision.modifications&.dig("tags")
          next if !Array(after).include?(pick_tag) || Array(before).include?(pick_tag)

          result[topic_id] = revision.user_id
        end
      result
    end

    # Image topics posted in the year that carry the pick tag, by members
    # who are still eligible.
    def year_topics(year)
      scope =
        Topic
          .where(category_id: critique_category_ids, archetype: Archetype.default, deleted_at: nil)
          .where(created_at: window(year))
          .where("topics.user_id > 0")
          .where(
            "EXISTS (SELECT 1 FROM topic_tags tt JOIN tags ON tags.id = tt.tag_id
             WHERE tt.topic_id = topics.id AND tags.name = ?)",
            GenreTags.pick_tag,
          )

      scope = EditorsPick.exclude_showcase(scope)

      if (group_ids = eligible_group_ids).present?
        scope =
          scope.where(
            "EXISTS (SELECT 1 FROM group_users gu
             WHERE gu.user_id = topics.user_id AND gu.group_id IN (?))",
            group_ids,
          )
      end

      scope.includes(:tags, :user, :image_upload).order(created_at: :desc).to_a
    end

    # {topic_id => genre} from the pick notes, for picks made through the
    # review queue (which asks the moderator which category the pick fills).
    def declared_genres(topic_ids)
      return {} if topic_ids.blank?

      notes =
        Post.where(
          topic_id: topic_ids,
          action_code: EditorsPick::ACTION_CODE,
          deleted_at: nil,
        ).pluck(:id, :topic_id)
      genres =
        PostCustomField
          .where(post_id: notes.map(&:first), name: EditorsPick::GENRE_FIELD)
          .pluck(:post_id, :value)
          .to_h
      notes.each_with_object({}) do |(post_id, topic_id), map|
        map[topic_id] = genres[post_id] if genres[post_id].present?
      end
    end

    # {topic_id => username} of the moderator who made each pick, where the
    # pick note records it.
    def pickers(topic_ids)
      ids = picker_ids(topic_ids)
      usernames = ::User.where(id: ids.values.uniq).pluck(:id, :username).to_h
      ids.transform_values { |user_id| usernames[user_id] }.compact
    end

    # {user_id => {picks:, critiques:}} — how many weekly picks each member
    # had in the year, and how many other members' images they critiqued
    # (distinct topics, replies of at least the minimum critique length).
    # Activity matters alongside the image when choosing winners.
    def activity(year, user_ids)
      return {} if user_ids.blank?

      range = window(year)
      params = {
        user_ids: user_ids,
        category_ids: critique_category_ids,
        window_start: range.begin,
        window_end: range.end,
        min_length: SiteSetting.npn_critique_min_reply_length,
        pick_tag: GenreTags.pick_tag,
      }

      critiques = DB.query(<<~SQL, params).to_h { |row| [row.user_id, row.topics] }
          SELECT p.user_id, COUNT(DISTINCT p.topic_id) AS topics
          FROM posts p
          JOIN topics t ON t.id = p.topic_id
          WHERE p.user_id IN (:user_ids)
            AND t.category_id IN (:category_ids)
            AND t.archetype = 'regular'
            AND t.deleted_at IS NULL
            AND t.user_id <> p.user_id
            AND p.deleted_at IS NULL
            AND p.post_type = 1
            AND p.post_number > 1
            AND LENGTH(p.raw) >= :min_length
            AND p.created_at >= :window_start
            AND p.created_at < :window_end
          GROUP BY p.user_id
        SQL

      picks = DB.query(<<~SQL, params).to_h { |row| [row.user_id, row.picks] }
          SELECT t.user_id, COUNT(DISTINCT t.id) AS picks
          FROM topics t
          JOIN topic_tags tt ON tt.topic_id = t.id
          JOIN tags ON tags.id = tt.tag_id
          WHERE t.user_id IN (:user_ids)
            AND t.category_id IN (:category_ids)
            AND t.deleted_at IS NULL
            AND tags.name = :pick_tag
            AND t.created_at >= :window_start
            AND t.created_at < :window_end
          GROUP BY t.user_id
        SQL

      user_ids.to_h { |id| [id, { picks: picks[id].to_i, critiques: critiques[id].to_i }] }
    end

    # The winners topic, in the shape of the 2025 announcement: a table of
    # contents, an intro to write, then First/Second/Third per category.
    def winners_markdown(year)
      places = YearEndPlace.where(year: year).includes(topic: %i[user image_upload]).to_a
      revised = revised_uploads(places.map(&:topic_id))
      entries = places.group_by(&:category)

      sections =
        categories.filter_map do |cat|
          placed = (entries[cat.key] || []).sort_by(&:place)
          next if placed.empty?

          lines = ["# #{cat.label}"]
          placed.each do |entry|
            topic = entry.topic
            next if topic.nil?

            lines << ""
            lines << "### #{PLACES[entry.place]}"
            lines << ""
            image = image_markdown(topic, revised[topic.id])
            lines << image if image
            lines << "“#{topic.title}” by @#{topic.user&.username}"
            lines << "[Comment on this photo](#{topic.url})"
          end
          lines.join("\n")
        end

      intro =
        I18n.t("npn_critique_engagement.year_end.winners_intro", year: year, url: gallery_url(year))
      recognition = YearEndGallery.find_by(year: year)&.recognition
      if recognition
        image_ids = recognition["images"].map { |entry| entry["topic_id"] }
        image_topics = Topic.where(id: image_ids).includes(:image_upload).index_by(&:id)
        image_revised = revised_uploads(image_ids)
        images =
          image_ids.filter_map do |id|
            topic = image_topics[id]
            image_markdown(topic, image_revised[id]) if topic
          end

        sections << [
          "## #{recognition["heading"]}: #{recognition["photographer"]}",
          "@#{recognition["username"]}",
          *recognition["text"],
          *images,
        ].join("\n\n")
      end

      ["<div data-theme-toc=\"true\"> </div>", intro, *sections].join("\n\n---\n\n")
    end

    # {User => message} for everyone who placed in the gallery's year or is
    # its Nature Photographer of the Year.
    def winner_messages(gallery)
      year = gallery.year
      places = YearEndPlace.where(year: year).includes(topic: :user).order(:place)
      labels = categories.to_h { |cat| [cat.key, cat.label] }
      url = gallery_url(year)
      scope = "npn_critique_engagement.year_end.winner_message"

      lines = Hash.new { |hash, user| hash[user] = [] }
      places.each do |entry|
        user = entry.topic&.user
        next if user.nil? || labels[entry.category].nil?

        lines[user] << I18n.t(
          "#{scope}.place_line",
          place: PLACES[entry.place],
          category: labels[entry.category],
          title: entry.topic.title,
          url: entry.topic.url,
        )
      end
      lines[gallery.recognition_user] << I18n.t("#{scope}.recognition_line") if gallery.recognition

      lines.to_h do |user, user_lines|
        raw = [
          I18n.t("#{scope}.opening", name: user.name.presence || user.username, year: year),
          *user_lines,
          I18n.t("#{scope}.closing", url: url),
        ].join("\n\n")
        [user, raw]
      end
    end

    # Members can win in only one category. Categories listed in
    # npn_year_end_one_award_exempt don't count toward that, either way:
    # placing there is always allowed, and a place there doesn't block one
    # elsewhere. Returns the other award ({username:, label:}) when giving
    # this topic a place in this category would break the rule.
    def award_conflict(year, category, topic_id)
      return nil if one_award_exempt?(category.key)

      user_id = Topic.where(id: topic_id).pick(:user_id)
      return nil if user_id.nil?

      other =
        YearEndPlace
          .joins(:topic)
          .where(year: year, topics: { user_id: user_id })
          .where.not(category: [category.key, *one_award_exempt_keys])
          .first
      return nil if other.nil?

      {
        username: User.where(id: user_id).pick(:username),
        label: self.category(other.category)&.label || other.category,
      }
    end

    def one_award_exempt?(key)
      one_award_exempt_keys.include?(key)
    end

    def one_award_exempt_keys
      SiteSetting.npn_year_end_one_award_exempt.to_s.split("|").map(&:strip).reject(&:blank?)
    end

    def gallery_url(year)
      "#{Discourse.base_url}/editors-picks/#{year}"
    end

    def winners_title(year)
      I18n.t("npn_critique_engagement.year_end.winners_title", year: year)
    end

    def critique_category_ids
      if (category_id = SiteSetting.npn_critique_category.presence&.to_i)
        ::Category.where("id = :id OR parent_category_id = :id", id: category_id).pluck(:id)
      else
        []
      end
    end

    # Written by discourse-npn-submissions when a Weekly Challenge entry is
    # posted: the title of that week's challenge.
    CHALLENGE_TITLE_FIELD = "npn_weekly_challenge_title"

    # {topic_id => challenge title} for Weekly Challenge entries. Uses the
    # title saved on the topic, and for older entries posted before it was
    # saved, the challenge that was running when the topic was created
    # (topics carrying the Weekly Challenge tag only, and only when
    # discourse-npn-weekly-challenge is installed).
    def challenge_titles(topics)
      topics = topics.to_a
      return {} if topics.empty?

      titles =
        ::TopicCustomField
          .where(topic_id: topics.map(&:id), name: CHALLENGE_TITLE_FIELD)
          .where.not(value: [nil, ""])
          .pluck(:topic_id, :value)
          .to_h

      missing = topics.reject { |topic| titles.key?(topic.id) }
      titles.merge(legacy_challenge_titles(missing))
    end

    def legacy_challenge_titles(topics)
      return {} if topics.empty? || !defined?(::DiscourseNpnWeeklyChallenge::Registry)

      tag_names =
        if ::SiteSetting.respond_to?(:npn_weekly_challenge_tag_name)
          ::SiteSetting.npn_weekly_challenge_tag_name.to_s.split("|").map(&:strip).compact_blank
        else
          []
        end
      tag_names = ["weekly-challenge"] if tag_names.empty?
      tagged =
        ::TopicTag
          .joins(:tag)
          .where(topic_id: topics.map(&:id), tags: { name: tag_names })
          .distinct
          .pluck(:topic_id)
          .to_set
      return {} if tagged.empty?

      registry = ::DiscourseNpnWeeklyChallenge::Registry
      challenges = registry.all # newest first
      topics.each_with_object({}) do |topic, result|
        next if tagged.exclude?(topic.id)
        challenge = challenges.find { |c| c.starts_at && c.starts_at <= topic.created_at }
        next if challenge.nil?
        window_end = registry.window_for(challenge)[1]
        next if window_end && topic.created_at >= window_end
        result[topic.id] = challenge.title
      end
    rescue StandardError => e
      Rails.logger.warn("[npn-critique-engagement] challenge titles: #{e.class}: #{e.message}")
      {}
    end

    # Set by discourse-npn-revised-critique on topics whose author posted a
    # revision. Always the last one uploaded.
    REVISED_UPLOAD_FIELD = "revised_image_upload_id"
    # The revisions in the first post, newest first unless the author moved
    # them.
    REVISION_BLOCK =
      /<!-- revised-critique-image:begin -->(.*?)<!-- revised-critique-image:end -->/m
    THUMBNAIL_MAX_WIDTH = 1200

    # {topic_id => Upload} for topics that have a revised image: the one at the
    # top of the post, since authors reorder their revisions by hand.
    def revised_uploads(topic_ids)
      return {} if topic_ids.blank?

      upload_ids =
        ::TopicCustomField
          .where(topic_id: topic_ids, name: REVISED_UPLOAD_FIELD)
          .where("value ~ '^[0-9]+$'")
          .pluck(:topic_id, :value)
          .to_h { |topic_id, value| [topic_id, value.to_i] }
      uploads = ::Upload.where(id: upload_ids.values.uniq).index_by(&:id)
      shas = top_revision_shas(upload_ids.keys)
      top_uploads = ::Upload.where(sha1: shas.values.uniq).index_by(&:sha1)

      upload_ids
        .filter_map do |topic_id, id|
          upload = top_uploads[shas[topic_id]] || uploads[id]
          [topic_id, upload] if upload
        end
        .to_h
    end

    def top_revision_shas(topic_ids)
      ::Post
        .where(topic_id: topic_ids, post_number: 1)
        .pluck(:topic_id, :raw)
        .filter_map do |topic_id, raw|
          short_url = raw[REVISION_BLOCK, 1]&.[](%r{upload://[a-zA-Z0-9]+})
          [topic_id, ::Upload.sha1_from_short_url(short_url)] if short_url
        end
        .to_h
    end

    # {topic_id => url} for the thumbnails on the year-end pages: the latest
    # revision where there is one, using the largest resized copy Discourse
    # already made (up to THUMBNAIL_MAX_WIDTH) so the grid doesn't load
    # full-size files.
    def revised_image_urls(topic_ids)
      uploads = revised_uploads(topic_ids)
      return {} if uploads.empty?

      resized =
        ::OptimizedImage
          .where(upload_id: uploads.values.map(&:id))
          .where("width <= ?", THUMBNAIL_MAX_WIDTH)
          .order(width: :desc)
          .group_by(&:upload_id)
          .transform_values(&:first)

      uploads.transform_values do |upload|
        url = resized[upload.id]&.url || upload.url
        ::UrlHelper.cook_url(url, secure: upload.secure?)
      end
    end

    private

    def image_markdown(topic, upload = nil)
      upload ||= topic.image_upload
      if upload
        size = upload.width && upload.height ? "|#{upload.width}x#{upload.height}" : ""
        "![#{topic.title}#{size}](#{upload.short_url})"
      elsif topic.image_url.present?
        "![#{topic.title}](#{topic.image_url})"
      end
    end

    def window_start_month_day
      month, day = SiteSetting.npn_year_end_window_start.to_s.split("-").map(&:to_i)
      Date.new(2000, month, day)
      [month, day]
    rescue StandardError
      [12, 15]
    end

    def eligible_group_ids
      names = SiteSetting.npn_year_end_eligible_groups.to_s.split("|").reject(&:blank?)
      return [] if names.empty?

      # group_list settings store ids; accept names too for hand-typed values.
      ids = names.select { |value| value.match?(/\A\d+\z/) }.map(&:to_i)
      ids + Group.where(name: names).pluck(:id)
    end
  end
end
