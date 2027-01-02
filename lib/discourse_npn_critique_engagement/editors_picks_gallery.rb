# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # The public Editors' Picks gallery at /editors-picks: every year's winners
  # in one place. 2018 to 2025 come from config/editors_picks_archive.json;
  # later years come from the places set on the year-end overview, once an
  # admin publishes them.
  module EditorsPicksGallery
    extend self

    ARCHIVE_PATH = File.expand_path("../../config/editors_picks_archive.json", __dir__)

    # Longest side, in pixels, of the resized copies the page asks for. It uses
    # nothing larger than the last one. The full-size photograph is in the critique.
    COPY_SIZES = [800, 1200].freeze
    # Each year on the front page is a 3x3 grid of its winners, cropped square.
    TILES_PER_YEAR = 9
    TILE_SIZE = 300
    ANNOUNCEMENT_PHOTOS = 5
    ANNOUNCEMENT_CACHE_KEY = "npn-editors-picks-announcement"
    # How many of the newest picks to look through for each category's latest.
    LATEST_CANDIDATES = 300
    RECOGNITION_IMAGE_LIMIT = 6
    HIDDEN_FROM_VISITORS_FIELD = "npn_hide_from_visitors"

    def archive
      @archive ||= JSON.parse(File.read(ARCHIVE_PATH))["years"].index_by { |entry| entry["year"] }
    end

    def published_years
      (archive.keys | YearEndGallery.published.pluck(:year)).sort.reverse
    end

    # Admins also see the years they can preview.
    def visible_years(guardian)
      years = published_years
      if guardian.is_admin?
        years |= YearEndPlace.distinct.pluck(:year) | YearEndGallery.pluck(:year)
      end
      years.sort.reverse
    end

    # The year whose announcement this topic is, if any.
    def year_for_topic(topic_id)
      archived = archive.each_value.find { |entry| entry["topic_id"] == topic_id }
      return archived["year"] if archived

      YearEndGallery.published.where(topic_id: topic_id).pick(:year)
    end

    # The saved winners for a published year, in the archive file's shape.
    def categories_from_places(year)
      places = YearEndPlace.where(year: year).order(:place).includes(topic: %i[user image_upload])
      places = places.select { |entry| entry.topic.present? }
      revised = YearEnd.revised_uploads(places.map(&:topic_id))
      by_category = places.group_by(&:category)

      YearEnd.categories.filter_map do |category|
        entries = by_category[category.key]
        next if entries.blank?

        {
          "label" => category.label,
          "winners" =>
            entries.map do |entry|
              topic = entry.topic
              topic_entry(topic, revised[topic.id]).merge("place" => entry.place)
            end,
        }
      end
    end

    # Everything the page shows for a year, or nil when this person can't see
    # that year.
    def page(year, guardian)
      return nil if visible_years(guardian).exclude?(year)

      gallery = YearEndGallery.find_by(year: year)
      Page.new(
        year: year,
        source: source_for(year, gallery),
        gallery: gallery,
        guardian: guardian,
      ).as_json
    end

    # The front page: each category's latest weekly pick, then the years.
    def overview(guardian)
      Overview.new(guardian).as_json
    end

    # {year:, photos:} while the newest published year is still news, else nil.
    def announcement
      days = SiteSetting.npn_editors_picks_banner_days
      return nil if days.zero?

      ::Discourse
        .cache
        .fetch(ANNOUNCEMENT_CACHE_KEY, expires_in: 10.minutes) do
          gallery = YearEndGallery.where("published_at > ?", days.days.ago).order(year: :desc).first
          gallery ? Announcement.new(gallery).as_json : {}
        end
        .presence
    end

    def clear_announcement_cache
      ::Discourse.cache.delete(ANNOUNCEMENT_CACHE_KEY)
      ::Site.clear_anon_cache!
    end

    def source_for(year, gallery)
      archive[year] ||
        {
          "topic_id" => gallery&.topic_id,
          "categories" => gallery&.published? ? gallery.categories : categories_from_places(year),
          "recognition" => gallery&.recognition,
        }.compact
    end

    # {genre slug => topic} with the newest pick in each genre the viewer can
    # see. A pick counts for the genre its moderator declared, or for the first
    # configured genre it is tagged with when none was recorded.
    def latest_picks(guardian)
      category_ids = YearEnd.critique_category_ids
      return {} if category_ids.empty?

      topics =
        ::Topic
          .where(category_id: category_ids, archetype: ::Archetype.default, visible: true)
          .where("topics.user_id > 0")
          .where.not(image_upload_id: nil)
          .where(
            id: ::TopicTag.joins(:tag).where(tags: { name: GenreTags.pick_tag }).select(:topic_id),
          )
          .includes(:tags, :user, :category, :image_upload)
          .order(created_at: :desc, id: :desc)
          .limit(LATEST_CANDIDATES)
      if guardian.anonymous?
        # Members who keep their topics from visitors aren't shown to them, so
        # the category's next pick stands in.
        topics =
          topics.where.not(
            user_id:
              ::UserCustomField.where(name: HIDDEN_FROM_VISITORS_FIELD, value: %w[t true]).select(
                :user_id,
              ),
          )
      end
      topics = topics.to_a
      declared = Feed.declared_pick_genres(topics.map(&:id))
      configured = Feed.pick_genre_order

      topics.each_with_object({}) do |topic, latest|
        genre = declared[topic.id] || (configured & topic.tags.map(&:name)).first
        next if genre.blank? || latest.key?(genre) || !guardian.can_see?(topic)
        latest[genre] = topic
      end
    end

    def weekly_picks_url(genre = nil)
      category = ::Category.find_by(id: SiteSetting.npn_critique_category)
      query = [
        ("category:#{category.slug}" if category),
        "tag:#{[genre, GenreTags.pick_tag].compact.join("+")}",
        "order:created",
      ].compact.join(" ")
      "#{Discourse.base_path}/filter?q=#{ERB::Util.url_encode(query)}"
    end

    # A topic in the archive file's winner shape, showing its latest revision.
    # Up to six of the member's Editors' Picks from the year to show with
    # Nature Photographer of the Year: the ones most moderators ranked in
    # their year-end top lists first, then the newest.
    def recognition_images(year, user)
      topics = YearEnd.year_topics(year).select { |topic| topic.user_id == user.id }
      return [] if topics.empty?

      revised = YearEnd.revised_uploads(topics.map(&:id))
      votes =
        YearEndEntry
          .where(year: year, topic_id: topics.map(&:id))
          .where.not(rank: nil)
          .group(:topic_id)
          .count

      topics
        .select { |topic| revised[topic.id] || topic.image_upload }
        .sort_by { |topic| [-votes.fetch(topic.id, 0), -topic.created_at.to_i] }
        .first(RECOGNITION_IMAGE_LIMIT)
        .map { |topic| topic_entry(topic, revised[topic.id]).slice("title", "topic_id", "image") }
    end

    def topic_entry(topic, revised_upload)
      {
        "title" => topic.title,
        "photographer" => topic.user && display_name(topic.user),
        "username" => topic.user&.username,
        "topic_id" => topic.id,
        "image" => (revised_upload || topic.image_upload)&.sha1,
      }.compact
    end

    def display_name(user)
      (SiteSetting.enable_names? && user.name.presence) || user.username
    end

    def small_enough?(image)
      image.width.present? && image.height.present? &&
        [image.width, image.height].max <= COPY_SIZES.last
    end

    # Copies of an upload the page can use at each size, keeping only those
    # that show the whole image.
    def whole_copies(upload, copies)
      return [] if upload.width.blank? || upload.height.blank?

      ratio = upload.width.to_f / upload.height
      copies
        .select do |copy|
          copy.url.present? && small_enough?(copy) && copy.height.positive? &&
            [copy.width, copy.height].max >= 300 &&
            (copy.width.to_f / copy.height / ratio - 1).abs < 0.02
        end
        .uniq(&:width)
        .sort_by(&:width)
    end

    def square_copy(copies)
      copies
        .select do |copy|
          copy.url.present? && copy.width == copy.height && copy.width.between?(200, 600)
        end
        .min_by(&:width)
    end

    def missing_square?(upload, copies)
      return false if upload.width.blank? || upload.height.blank?

      [upload.width, upload.height].min >= TILE_SIZE && square_copy(copies).nil?
    end

    def missing_sizes(upload, copies)
      return [] if upload.width.blank? || upload.height.blank?

      whole = whole_copies(upload, copies)
      COPY_SIZES.select do |size|
        [upload.width, upload.height].max > size &&
          whole.none? { |copy| [copy.width, copy.height].max.between?(size * 0.7, size * 1.3) }
      end
    end

    class Page
      attr_reader :year, :source, :gallery, :guardian

      def initialize(year:, source:, gallery:, guardian:)
        @year = year
        @source = source
        @gallery = gallery
        @guardian = guardian
      end

      def as_json
        json = {
          year: year,
          years: EditorsPicksGallery.visible_years(guardian),
          draft: EditorsPicksGallery.published_years.exclude?(year),
          intro: intro,
          topic_url: visible_topic_url(source["topic_id"]),
          categories:
            source["categories"].map.with_index do |category, index|
              {
                id: "category-#{index + 1}",
                label: category["label"],
                winners: category["winners"].map { |winner| winner_json(winner) },
              }
            end,
          recognition: recognition_json,
        }
        enqueue_missing_copies
        json
      end

      private

      def entries
        @entries ||=
          source["categories"].flat_map { |category| category["winners"] } +
            (source.dig("recognition", "images") || [])
      end

      def topics
        @topics ||=
          ::Topic
            .where(id: [source["topic_id"], *entries.map { |entry| entry["topic_id"] }].compact)
            .includes(:user, :category)
            .index_by(&:id)
      end

      def uploads
        @uploads ||=
          ::Upload
            .where(sha1: entries.filter_map { |entry| entry["image"] })
            .includes(:optimized_images)
            .index_by(&:sha1)
      end

      def users_by_username
        @users_by_username ||=
          begin
            names = [*entries, source["recognition"]].compact.filter_map { |e| e["username"] }
            ::User.where(username_lower: names.map(&:downcase)).index_by(&:username_lower)
          end
      end

      def users
        @users ||= (topics.values.filter_map(&:user) + users_by_username.values).uniq
      end

      def anonymized_ids
        @anonymized_ids ||=
          ::UserHistory
            .where(action: ::UserHistory.actions[:anonymize_user], target_user_id: users.map(&:id))
            .pluck(:target_user_id)
            .to_set
      end

      # Members who keep their topics from visitors keep their winning
      # photographs from them too.
      def hidden_ids
        @hidden_ids ||=
          if guardian.authenticated?
            Set.new
          else
            ::UserCustomField
              .where(user_id: users.map(&:id), name: HIDDEN_FROM_VISITORS_FIELD)
              .where(value: %w[t true])
              .pluck(:user_id)
              .to_set
          end
      end

      def challenge_titles
        @challenge_titles ||= YearEnd.challenge_titles(topics.values)
      end

      def photographer(entry)
        topics[entry["topic_id"]]&.user || users_by_username[entry["username"]&.downcase]
      end

      # Threads of members whose account was closed (AccountClosing::Closer) belong
      # to the system account, deleted ones too.
      def closed_topic_ids
        @closed_topic_ids ||=
          ::Topic
            .with_deleted
            .where(id: entries.filter_map { |entry| entry["topic_id"] })
            .where(user_id: ::Discourse::SYSTEM_USER_ID)
            .pluck(:id)
            .to_set
      end

      def closed?(entry)
        closed_topic_ids.include?(entry["topic_id"])
      end

      def former_member?(entry, user)
        entry["photographer"].blank? || closed?(entry) ||
          (user.present? && anonymized_ids.include?(user.id))
      end

      def winner_json(entry)
        user = photographer(entry)
        former = former_member?(entry, user)
        members_only = user.present? && hidden_ids.include?(user.id)

        {
          place: entry["place"],
          title: closed?(entry) ? nil : entry["title"],
          photographer: former ? nil : entry["photographer"],
          username: former ? nil : linked_username(user),
          url: members_only ? nil : visible_topic_url(entry["topic_id"]),
          challenge_title: challenge_titles[entry["topic_id"]],
          members_only: members_only,
          image: former || members_only ? nil : image_json(entry),
        }
      end

      # Without it the page shows a name that isn't a link.
      def linked_username(user)
        user.username if guardian.can_see_profile?(user)
      end

      def recognition_json
        recognition = source["recognition"]
        return nil if recognition.nil?

        user = users_by_username[recognition["username"].downcase]
        return nil if user && anonymized_ids.include?(user.id)
        return nil if recognition["images"]&.any? { |entry| closed?(entry) }

        {
          heading: recognition["heading"],
          photographer: recognition["photographer"],
          username: linked_username(user),
          text: recognition["text"],
          images:
            (recognition["images"] || []).map do |entry|
              members_only = user.present? && hidden_ids.include?(user.id)
              {
                title: entry["title"],
                url: members_only ? nil : visible_topic_url(entry["topic_id"]),
                image: members_only ? nil : image_json(entry),
              }
            end,
        }
      end

      def intro
        return nil if gallery&.intro.blank?
        ::PrettyText.cook(gallery.intro)
      end

      def visible_topic_url(topic_id)
        topic = topics[topic_id]
        topic.relative_url if topic && guardian.can_see?(topic)
      end

      def image_json(entry)
        if entry["image_url"]
          return { src: entry["image_url"], width: entry["width"], height: entry["height"] }
        end

        upload = uploads[entry["image"]]
        return nil if upload.nil?

        copies = EditorsPicksGallery.whole_copies(upload, upload.optimized_images)
        sources = copies.map { |copy| [cook(copy.url, upload), copy.width] }
        if EditorsPicksGallery.small_enough?(upload)
          sources << [cook(upload.url, upload), upload.width]
        end
        # No picture until the job below has made the copies.
        return nil if sources.empty?

        {
          src: sources.last.first,
          srcset: sources.map { |url, width| "#{url} #{width}w" }.join(", "),
          width: upload.width,
          height: upload.height,
        }
      end

      def cook(url, upload)
        ::UrlHelper.cook_url(url, secure: upload.secure?)
      end

      def enqueue_missing_copies
        return if ::Discourse.readonly_mode?

        ids =
          uploads
            .values
            .select do |upload|
              EditorsPicksGallery.missing_sizes(upload, upload.optimized_images).any?
            end
            .map(&:id)
        enqueue_copies(upload_ids: ids)
      end

      # First places from every category, then second and third places to fill
      # the grid. skip_tile marks a photograph the crop would spoil. A few extra
      # stand in for photographs that can't be shown.
      def tile_entries(year, gallery)
        EditorsPicksGallery.source_for(year, gallery)["categories"]
          .flat_map { |category| category["winners"] }
          .select { |winner| winner["image"] && !winner["skip_tile"] }
          .sort_by
          .with_index { |winner, index| [winner["place"], index] }
          .first(TILES_PER_YEAR + 5)
      end

      def tile_src(entry)
        user = photographer(entry)
        return nil if former_member?(entry, user) || (user && hidden_ids.include?(user.id))

        upload = uploads[entry["image"]]
        return nil if upload.nil?

        square = EditorsPicksGallery.square_copy(upload.optimized_images)
        square ? cook(square.url, upload) : image_json(entry)&.dig(:src)
      end

      def missing_squares(entries)
        entries
          .filter_map { |entry| uploads[entry["image"]] }
          .uniq
          .select { |upload| EditorsPicksGallery.missing_square?(upload, upload.optimized_images) }
      end

      # At most once a day, so a photograph that can't be resized isn't tried on
      # every visit.
      def enqueue_copies(args)
        return if args.values.all?(&:empty?)

        key = "npn-editors-picks-copies-#{year}"
        if ::Discourse.redis.set(key, 1, nx: true, ex: 1.day.to_i)
          ::Jobs.enqueue(:npn_editors_picks_copies, args)
        end
      end
    end

    class Overview < Page
      def initialize(guardian)
        @galleries = YearEndGallery.all.index_by(&:year)
        @visible_years = EditorsPicksGallery.visible_years(guardian)
        @latest = EditorsPicksGallery.latest_picks(guardian)
        revised = YearEnd.revised_uploads(@latest.values.map(&:id))
        @picks =
          @latest.transform_values do |topic|
            EditorsPicksGallery.topic_entry(topic, revised[topic.id])
          end
        @tile_entries = @visible_years.index_with { |year| tile_entries(year, @galleries[year]) }

        winners = @picks.values + @tile_entries.values.flatten
        super(
          year: "front-page",
          source: {
            "categories" => [{ "winners" => winners }],
          },
          gallery: nil,
          guardian: guardian,
        )
      end

      def as_json
        published = EditorsPicksGallery.published_years
        json = {
          criteria_url: SiteSetting.npn_editors_picks_criteria_url.presence,
          archive_url: SiteSetting.npn_editors_picks_archive_url.presence,
          all_picks_url: EditorsPicksGallery.weekly_picks_url,
          categories:
            Feed.pick_genre_config.map do |genre|
              pick = @picks[genre[:slug]]
              {
                label: genre[:label],
                url: EditorsPicksGallery.weekly_picks_url(genre[:slug]),
                pick: pick && winner_json(pick),
              }
            end,
          years:
            @visible_years.map do |year|
              {
                year: year,
                draft: published.exclude?(year),
                tiles:
                  @tile_entries[year]
                    .lazy
                    .filter_map { |entry| tile_src(entry) }
                    .first(TILES_PER_YEAR),
              }
            end,
        }
        enqueue_missing_copies
        json
      end

      private

      def enqueue_missing_copies
        return if ::Discourse.readonly_mode?

        whole =
          @picks
            .values
            .filter_map { |entry| uploads[entry["image"]] }
            .select do |upload|
              EditorsPicksGallery.missing_sizes(upload, upload.optimized_images).any?
            end
        square = missing_squares(@tile_entries.values.flatten)

        enqueue_copies(upload_ids: whole.map(&:id), square_upload_ids: square.map(&:id))
      end
    end

    # The banner for a newly published year. Every visitor gets the same one, so
    # it only holds photographs a signed-out visitor may see.
    class Announcement < Page
      def initialize(gallery)
        @entries = tile_entries(gallery.year, gallery)
        super(
          year: "announcement-#{gallery.year}",
          source: {
            "categories" => [{ "winners" => @entries }],
          },
          gallery: gallery,
          guardian: ::Guardian.new,
        )
      end

      def as_json
        if !::Discourse.readonly_mode?
          enqueue_copies(square_upload_ids: missing_squares(@entries).map(&:id))
        end
        {
          year: gallery.year,
          photos: @entries.lazy.filter_map { |entry| tile_src(entry) }.first(ANNOUNCEMENT_PHOTOS),
        }
      end
    end
  end
end
