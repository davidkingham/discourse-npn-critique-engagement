# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # Everything that an administrator sees before anything changes. The digest
    # ties the button to what was on the page: if anything in it has changed by the
    # time a run starts, the run stops.
    class Preview
      VIMEO = %r{https?://(?:player\.|www\.)?vimeo\.com/[^\s()\[\]"'<>]+}i
      VIMEO_NUMBER = %r{\.com/(\d+)(?!\w)|/(?:videos?|review|channels/[^/]+)/(\d+)(?!\w)}i
      # Where discourse-npn-vimeo-upload notes who uploaded a video.
      VIMEO_UPLOADS = "discourse-npn-vimeo-upload"

      def initialize(user, inventory: Inventory.new(user), others_posts: nil)
        @user = user
        @inventory = inventory
        @others_posts = others_posts || OthersPosts.new(inventory)
      end

      def digest
        Digest::SHA256.hexdigest("#{@inventory.digest}#{@others_posts.digest}")
      end

      def as_json(*)
        {
          digest: digest,
          counts: @inventory.counts,
          conversations: conversations(@inventory.conversation_ids),
          doubtful_conversations: conversations(@inventory.doubtful_conversation_ids),
          shared_posts: shared_posts,
          others_posts: @others_posts.entries.map { |entry| entry_json(entry) },
          emails: @user.user_emails.order(primary: :desc).pluck(:email),
          mentions: mentions,
          videos: videos,
          archive_years: archive_years,
          web_hooks: web_hooks,
          days_in_bin: SiteSetting.purge_deleted_uploads_grace_period_days,
        }
      end

      private

      # With how many messages are from other people, so that somebody can look.
      def conversations(ids)
        messages =
          Post
            .with_deleted
            .where(topic_id: ids)
            .where("posts.user_id IS DISTINCT FROM ?", @user.id)
            .group(:topic_id)
            .count
        Topic
          .with_deleted
          .where(id: ids)
          .order(:created_at)
          .map do |topic|
            {
              id: topic.id,
              title: topic.title,
              url: topic.relative_url,
              created_at: topic.created_at,
              others_messages: messages[topic.id].to_i,
            }
          end
      end

      # The member's posts that other people wrote in, so that somebody can look.
      def shared_posts
        posts = Post.with_deleted.where(id: @inventory.shared_post_ids).order(:created_at, :id).to_a
        topics = Topic.with_deleted.where(id: posts.map(&:topic_id)).index_by(&:id)
        posts.map do |post|
          post.topic = topics[post.topic_id]
          { id: post.id, title: post.topic&.title, url: post.url }
        end
      end

      def entry_json(entry)
        post = entry.post
        {
          id: post.id,
          username: authors[post.user_id],
          url: post.full_url,
          title: entry.topic&.title,
          created_at: post.created_at,
          deleted: post.deleted_at.present? || entry.topic&.deleted_at.present?,
          private: entry.topic&.private_message?,
          # It shows the photograph in a way that only a person can take out.
          by_hand: entry.photograph_out_of_reach?,
          places:
            entry.places.each_with_index.map do |place, index|
              images = images_in(place)
              # The page doesn't tick it with the others, and says why.
              mixed = place.kind != "other_picture" && !ownership.only_theirs?(place)
              {
                key: entry.key(index),
                kind: place.kind,
                # A picture says enough, unless there's more to the place.
                text: (place.text if place.sha1.nil? || mixed || images.empty?),
                images: images,
                mixed: mixed || nil,
              }.compact
            end,
        }
      end

      def authors
        @authors ||=
          User
            .where(id: @others_posts.entries.map { |entry| entry.post.user_id })
            .pluck(:id, :username)
            .to_h
      end

      def ownership
        @ownership ||= Ownership.new(@inventory, places)
      end

      # Every picture that goes with the place.
      def images_in(place)
        uploads
          .values_at(*Excerpts.sha1s_in(place.text))
          .compact
          .select { |upload| FileHelper.is_supported_image?(upload.url) }
          .map { |upload| UrlHelper.cook_url(upload.url, secure: upload.secure?) }
      end

      def uploads
        @uploads ||=
          Upload.where(
            sha1: places.flat_map { |place| Excerpts.sha1s_in(place.text) }.uniq,
          ).index_by(&:sha1)
      end

      def places
        @places ||= @others_posts.entries.flat_map(&:places)
      end

      # Other members' posts that name the member without quoting them. Those keep
      # the name.
      def mentions
        names = AccountClosing.usernames(@user)
        Post
          .where("posts.user_id IS DISTINCT FROM ?", @user.id)
          .where.not(topic_id: @inventory.whole_topic_ids)
          .where(
            "raw ILIKE ANY (ARRAY[?])",
            names.map { |name| "%@#{Post.sanitize_sql_like(name)}%" },
          )
          .where("raw ~* ?", "@(#{names.map { |name| Regexp.escape(name) }.join("|")})(?![\\w-])")
          .count
      end

      # Videos are on Vimeo, out of the forum's reach. `certain` are those that the
      # member uploaded with NPN's own button. Without a note of who did, like for a
      # pasted link, somebody has to look at the video first. It leaves out what
      # somebody else uploaded, and what the member only quotes.
      def videos
        raws =
          Post
            .with_deleted
            .where(id: @inventory.post_ids)
            .where("raw ILIKE '%vimeo.com/%'")
            .pluck(:raw)
        addresses = raws.flat_map { |raw| raw.scan(VIMEO) }.uniq
        outside_quotes = raws.flat_map { |raw| Excerpts.without_quotes(raw).scan(VIMEO) }.to_set
        uploaders = uploaders_of(addresses)
        addresses.filter_map do |address|
          uploader_id = uploaders[address]
          next if uploader_id ? uploader_id != @user.id : outside_quotes.exclude?(address)
          { url: address, certain: uploader_id.present? }
        end
      end

      # {address => user id}, without those that nothing is noted for. An account that
      # is gone can have been merged into this one, so it says nothing either.
      def uploaders_of(addresses)
        keys =
          addresses.index_with do |address|
            number = address.match(VIMEO_NUMBER)&.captures&.compact&.first
            "video:#{number}" if number
          end
        notes = PluginStore.get_all(VIMEO_UPLOADS, keys.values.compact.uniq)
        user_ids = notes.transform_values { |note| note["user_id"] }
        known = User.where(id: user_ids.values).pluck(:id).to_set
        keys.transform_values { |key| user_ids[key] if known.include?(user_ids[key]) }.compact
      end

      # Other services that the forum sends deleted posts to, text and all. One that
      # hears only about the account isn't among them.
      def web_hooks
        %i[post_destroyed topic_destroyed]
          .flat_map { |event| WebHook.active_web_hooks(event).pluck(:id) }
          .uniq
          .size
      end

      # Years of the Editors' Picks gallery that are in this plugin's own file. A few
      # of its entries have no username, only the photographer's name.
      def archive_years
        names = names_in_archive(*AccountClosing.usernames(@user), @user.name)
        EditorsPicksGallery
          .archive
          .select do |_, year|
            entries = year["categories"].flat_map { |category| category["winners"] }
            [*entries, year["recognition"]].compact.any? do |entry|
              names.intersect?(names_in_archive(entry["username"], entry["photographer"]))
            end
          end
          .keys
      end

      def names_in_archive(*names)
        names.filter_map { |name| name.presence&.downcase&.tr("_", " ") }
      end
    end
  end
end
