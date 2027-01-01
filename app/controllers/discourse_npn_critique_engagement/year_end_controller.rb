# frozen_string_literal: true

# Referenced in the class body below, and this file can be autoloaded before
# after_initialize has required the libs.
require_relative "../../../lib/discourse_npn_critique_engagement/pick_week"
require_relative "../../../lib/discourse_npn_critique_engagement/year_end"

module DiscourseNpnCritiqueEngagement
  # The year-end Editors' Picks shortlists. Each moderator goes through their
  # category's weekly picks for the year, stars the possibles, and ranks their
  # own top list. An admin sees every category with the moderators' lists
  # combined, sets First, Second, and Third, and gets the winners topic built
  # from them.
  class YearEndController < ::ApplicationController
    requires_plugin DiscourseNpnCritiqueEngagement::PLUGIN_NAME
    requires_login
    before_action :ensure_staff
    before_action :ensure_admin, only: %i[overview place winners save_gallery unpublish_gallery]

    # GET /moderate/year-end?year=2026&category=avian
    def show
      respond_to do |format|
        format.html { render html: nil, layout: true }
        format.json do
          picks = YearEnd.picks_by_category(year)
          statuses = YearEndStatus.where(year: year, user_id: current_user.id).index_by(&:category)
          top_counts =
            YearEndEntry
              .where(year: year, user_id: current_user.id)
              .where.not(rank: nil)
              .group(:category)
              .count

          render json: {
                   year: year,
                   window: window_json,
                   top_count: top_count,
                   is_admin: current_user.admin?,
                   categories:
                     YearEnd.categories.map do |cat|
                       {
                         key: cat.key,
                         label: cat.label,
                         can_edit: YearEnd.can_edit?(current_user, cat),
                         picks: picks[cat.key].size,
                         top: top_counts[cat.key].to_i,
                         submitted: status_json(statuses[cat.key]),
                       }
                     end,
                   category: selected_category && category_json(selected_category, picks),
                 }
        end
      end
    end

    # PUT /moderate/year-end/entry
    # Star or unstar a pick as a possible on your own list, or save its note.
    # Removing a ranked pick takes it out of your top list too.
    def entry
      cat = editable_category
      topic_id = params.require(:topic_id).to_i
      ensure_pick!(cat, topic_id)
      existing = my_list(cat).find_by(topic_id: topic_id)

      if params[:state] == "none"
        existing&.destroy!
        compact_ranks!(cat)
      else
        row =
          existing ||
            YearEndEntry.new(year: year, category: cat.key, topic_id: topic_id, user: current_user)
        row.note = params[:note].to_s.strip.presence if params.key?(:note)
        return render_json_error(row.errors.full_messages.first, status: 422) if !row.valid?
        row.save!
      end

      render json: category_json(cat)
    end

    # PUT /moderate/year-end/order  topic_ids[]=…
    # Your ranked top list, best first. Anything you ranked before and left
    # out of the new list goes back to being a possible.
    def order
      cat = editable_category
      topic_ids = Array(params[:topic_ids]).map(&:to_i).uniq
      if topic_ids.size > top_count
        return(
          render_json_error(
            I18n.t("npn_critique_engagement.year_end.too_many", count: top_count),
            status: 422,
          )
        )
      end
      ensure_pick!(cat, *topic_ids)

      YearEndEntry.transaction do
        scope = my_list(cat)
        scope.where.not(topic_id: topic_ids).update_all(rank: nil)
        topic_ids.each_with_index do |topic_id, index|
          row =
            scope.find_by(topic_id: topic_id) ||
              YearEndEntry.new(
                year: year,
                category: cat.key,
                topic_id: topic_id,
                user: current_user,
              )
          row.rank = index + 1
          row.save!
        end
      end

      render json: category_json(cat)
    end

    # PUT /moderate/year-end/submit  done=true|false
    def submit
      cat = editable_category
      if params[:done].to_s == "false"
        YearEndStatus.where(year: year, category: cat.key, user_id: current_user.id).destroy_all
      else
        status =
          YearEndStatus.find_or_initialize_by(
            year: year,
            category: cat.key,
            user_id: current_user.id,
          )
        status.update!(submitted_at: Time.zone.now)
      end

      render json: category_json(cat)
    end

    # GET /moderate/year-end/overview.json?year=2026
    # Admin only: every category with its moderators' lists combined. Each
    # image appears once, with who ranked it where and their notes, the
    # photographer's picks and critiques for the year, and which other
    # categories they're ranked or placed in (only one award per person).
    def overview
      respond_to do |format|
        format.html { render html: nil, layout: true }
        format.json { render json: overview_json }
      end
    end

    # PUT /moderate/year-end/place  place=1|2|3 (blank clears)
    # One image per place per category, so setting a place moves it off
    # whichever image held it.
    def place
      cat = category_param!
      topic_id = params.require(:topic_id).to_i
      ensure_pick!(cat, topic_id)

      place = params[:place].presence&.to_i
      raise Discourse::InvalidParameters.new(:place) if place && !YearEnd::PLACES.key?(place)

      if place && (conflict = YearEnd.award_conflict(year, cat, topic_id))
        return(
          render_json_error(
            I18n.t(
              "npn_critique_engagement.year_end.one_award",
              username: conflict[:username],
              category: conflict[:label],
            ),
            status: 422,
          )
        )
      end

      YearEndPlace.transaction do
        scope = YearEndPlace.where(year: year, category: cat.key)
        scope.where(topic_id: topic_id).destroy_all
        if place
          scope.where(place: place).destroy_all
          scope.create!(topic_id: topic_id, place: place, user: current_user)
        end
      end

      YearEndGallery.published.find_by(year: year)&.snapshot!

      render json: { topic_id: topic_id, category: cat.key, place: place }
    end

    # GET /moderate/year-end/winners.json?year=2026
    def winners
      render json: { title: YearEnd.winners_title(year), raw: YearEnd.winners_markdown(year) }
    end

    # PUT /moderate/year-end/gallery  year, topic_url, intro, recognition_username,
    # recognition_text, publish=true|false
    # Saves what goes with the winners on the year's gallery page, and with
    # publish makes the page public.
    def save_gallery
      raise Discourse::InvalidParameters.new(:year) if EditorsPicksGallery.archive.key?(year)

      if params[:topic_url].present? && announcement_topic.nil?
        return(
          render_json_error(I18n.t("npn_critique_engagement.year_end.topic_not_found"), status: 422)
        )
      end

      recognition_user = nil
      if (username = params[:recognition_username].to_s.strip.delete_prefix("@")).present?
        recognition_user = ::User.find_by_username(username)
        if recognition_user.nil?
          return(
            render_json_error(
              I18n.t("npn_critique_engagement.year_end.recognition_user_not_found"),
              status: 422,
            )
          )
        end
      end

      gallery = YearEndGallery.find_or_initialize_by(year: year)
      gallery.assign_attributes(
        user: current_user,
        topic: announcement_topic,
        intro: params[:intro].to_s.strip.presence,
        recognition_user: recognition_user,
        recognition_text: params[:recognition_text].to_s.strip.presence,
      )
      gallery.published_at ||= Time.zone.now if params[:publish].to_s == "true"

      if gallery.published?
        gallery.categories = EditorsPicksGallery.categories_from_places(year)
        if gallery.categories.blank?
          return(
            render_json_error(I18n.t("npn_critique_engagement.year_end.no_winners"), status: 422)
          )
        end
      end

      if gallery.save
        if gallery.published? && gallery.winners_notified_at.nil?
          ::Jobs.enqueue(:npn_year_end_notify_winners, gallery_id: gallery.id)
        end
        render json: gallery_json(gallery)
      else
        render_json_error(gallery)
      end
    end

    # DELETE /moderate/year-end/gallery?year=2026
    def unpublish_gallery
      gallery = YearEndGallery.find_by(year: year)
      raise Discourse::NotFound if gallery.nil?

      gallery.update!(published_at: nil)
      render json: gallery_json(gallery)
    end

    private

    def ensure_staff
      raise Discourse::InvalidAccess.new if !current_user&.staff?
    end

    def ensure_admin
      raise Discourse::InvalidAccess.new if !current_user&.admin?
    end

    def year
      @year ||=
        if params[:year].present?
          value = params[:year].to_i
          raise Discourse::InvalidParameters.new(:year) if value < 2000 || value > 2100
          value
        else
          YearEnd.default_year
        end
    end

    def top_count
      SiteSetting.npn_year_end_top_count
    end

    # Accepts a pasted topic address or a bare topic id.
    def announcement_topic
      return @announcement_topic if defined?(@announcement_topic)

      id = params[:topic_url].to_s[%r{(?:\A|/t/(?:[^/]+/)?)(\d+)}, 1]
      @announcement_topic = id && Topic.find_by(id: id, archetype: Archetype.default)
    end

    def gallery_json(gallery)
      {
        published_at: gallery&.published_at,
        topic_url: gallery&.topic&.url,
        intro: gallery&.intro,
        recognition_username: gallery&.recognition_user&.username,
        recognition_text: gallery&.recognition_text,
      }
    end

    def window_json
      range = YearEnd.window(year)
      { start: range.begin.to_date, end: (range.end - 1.day).to_date }
    end

    def selected_category
      return @selected_category if defined?(@selected_category)

      @selected_category = params[:category].present? ? YearEnd.category(params[:category]) : nil
    end

    def category_param!
      cat = YearEnd.category(params.require(:category))
      raise Discourse::InvalidParameters.new(:category) if cat.nil?
      cat
    end

    def editable_category
      cat = category_param!
      raise Discourse::InvalidAccess.new if !YearEnd.can_edit?(current_user, cat)
      cat
    end

    # Only the category's own picks for the year can go on its lists.
    def ensure_pick!(cat, *topic_ids)
      allowed = YearEnd.picks(year, cat).map(&:id)
      raise Discourse::InvalidParameters.new(:topic_id) if (topic_ids - allowed).any?
    end

    def my_list(cat)
      YearEndEntry.for_list(year, cat.key, current_user)
    end

    # Unranking from the middle leaves a gap; close it so ranks stay 1..n.
    def compact_ranks!(cat)
      my_list(cat).ranked.each_with_index do |row, index|
        row.update_column(:rank, index + 1) if row.rank != index + 1
      end
    end

    def status_json(status)
      status && { submitted_at: status.submitted_at }
    end

    def category_json(cat, picks_by_category = nil)
      topics = picks_by_category ? picks_by_category[cat.key] : YearEnd.picks(year, cat)
      entries = my_list(cat).index_by(&:topic_id)
      activity = YearEnd.activity(year, topics.map(&:user_id).uniq)
      pickers = YearEnd.pickers(topics.map(&:id))
      status = YearEndStatus.find_by(year: year, category: cat.key, user_id: current_user.id)

      revised = YearEnd.revised_image_urls(topics.map(&:id))
      themes = YearEnd.challenge_titles(topics)

      {
        key: cat.key,
        label: cat.label,
        can_edit: YearEnd.can_edit?(current_user, cat),
        submitted: status_json(status),
        picks:
          topics.map do |topic|
            topic_json(topic, revised, themes).merge(entry_json(entries[topic.id])).merge(
              picked_by: pickers[topic.id],
              activity: activity[topic.user_id],
            )
          end,
      }
    end

    def overview_json
      entries =
        YearEndEntry
          .where(year: year)
          .where.not(rank: nil)
          .includes(:user, topic: %i[user image_upload])
          .to_a
          .select { |entry| entry.topic.present? }
      places = YearEndPlace.where(year: year).to_a
      place_for = places.to_h { |row| [[row.category, row.topic_id], row.place] }
      place_topics =
        Topic.where(id: places.map(&:topic_id)).includes(:user, :image_upload).index_by(&:id)

      # {category => {topic_id => {topic:, votes: [entries]}}}
      rows = Hash.new { |hash, key| hash[key] = {} }
      entries.each do |entry|
        row = rows[entry.category][entry.topic_id] ||= { topic: entry.topic, votes: [] }
        row[:votes] << entry
      end
      # A placed image stays on the overview even if every moderator later
      # took it off their list.
      places.each do |placed|
        topic = place_topics[placed.topic_id]
        next if topic.nil?
        rows[placed.category][placed.topic_id] ||= { topic: topic, votes: [] }
      end

      labels = YearEnd.categories.to_h { |cat| [cat.key, cat.label] }
      appearances = Hash.new { |hash, key| hash[key] = [] }
      rows.each do |category, by_topic|
        by_topic.each_value do |row|
          topic = row[:topic]
          appearances[topic.user_id] << {
            category: category,
            label: labels[category] || category,
            topic_id: topic.id,
            title: topic.title,
            place: place_for[[category, topic.id]],
          }
        end
      end

      activity = YearEnd.activity(year, appearances.keys)
      revised = YearEnd.revised_image_urls(rows.values.flat_map(&:keys).uniq)
      themes =
        YearEnd.challenge_titles(
          rows.values.flat_map { |by_topic| by_topic.values.map { |row| row[:topic] } }.uniq,
        )
      statuses = YearEndStatus.where(year: year).includes(:user).group_by(&:category)
      listers = entries.group_by(&:category).transform_values { |list| list.map(&:user).uniq }

      {
        year: year,
        window: window_json,
        top_count: top_count,
        gallery:
          (
            if !EditorsPicksGallery.archive.key?(year)
              gallery_json(YearEndGallery.find_by(year: year))
            end
          ),
        categories:
          YearEnd.categories.map do |cat|
            {
              key: cat.key,
              label: cat.label,
              one_award_exempt: YearEnd.one_award_exempt?(cat.key),
              moderators: moderators_json(listers[cat.key], statuses[cat.key]),
              entries:
                rows[cat.key]
                  .values
                  .map do |row|
                    overview_row(cat, row, place_for, activity, appearances, revised, themes)
                  end
                  .sort_by { |row| [-row[:votes].size, -row[:score], row[:topic_id]] },
            }
          end,
      }
    end

    # One image on the overview. score adds up the moderators' ranks (first
    # of five is worth 5, fifth is worth 1) to order images that the same
    # number of moderators chose.
    def overview_row(cat, row, place_for, activity, appearances, revised, themes)
      topic = row[:topic]
      votes = row[:votes].sort_by(&:rank)

      topic_json(topic, revised, themes).merge(
        place: place_for[[cat.key, topic.id]],
        votes:
          votes.map { |vote| { username: vote.user&.username, rank: vote.rank, note: vote.note } },
        score: votes.sum { |vote| [top_count + 1 - vote.rank, 1].max },
        activity: activity[topic.user_id],
        also_in:
          appearances[topic.user_id].reject do |other|
            (other[:category] == cat.key && other[:topic_id] == topic.id) ||
              YearEnd.one_award_exempt?(other[:category]) || YearEnd.one_award_exempt?(cat.key)
          end,
      )
    end

    def moderators_json(listers, statuses)
      done = (statuses || []).index_by(&:user_id)
      users = ((listers || []) + (statuses || []).map(&:user)).compact.uniq
      users.map { |user| { username: user.username, submitted_at: done[user.id]&.submitted_at } }
    end

    # revised: {topic_id => url} from YearEnd.revised_image_urls. A topic with
    # a revision shows its latest revision instead of the original.
    # themes: {topic_id => Weekly Challenge title} from YearEnd.challenge_titles.
    def topic_json(topic, revised = {}, themes = {})
      {
        topic_id: topic.id,
        title: topic.title,
        url: topic.relative_url,
        image_url: revised[topic.id] || topic.image_url,
        revised: revised.key?(topic.id),
        challenge_title: themes[topic.id],
        created_at: topic.created_at,
        username: topic.user&.username,
        name: topic.user&.name,
        avatar_template: topic.user&.avatar_template,
      }
    end

    def entry_json(entry)
      { starred: entry.present?, rank: entry&.rank, note: entry&.note }
    end
  end
end
