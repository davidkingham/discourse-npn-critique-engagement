# frozen_string_literal: true

# Referenced in the class body below, and this file can be autoloaded before
# after_initialize has required the libs.
require_relative "../../../lib/discourse_npn_critique_engagement/pick_week"
require_relative "../../../lib/discourse_npn_critique_engagement/year_end"

module DiscourseNpnCritiqueEngagement
  # The year-end Editors' Picks shortlists. Moderators go through their
  # category's weekly picks for the year, star the possibles, and rank a top
  # list. An admin sees every category's list side by side, sets First,
  # Second, and Third, and gets the winners topic built from them.
  class YearEndController < ::ApplicationController
    requires_plugin DiscourseNpnCritiqueEngagement::PLUGIN_NAME
    requires_login
    before_action :ensure_staff
    before_action :ensure_admin, only: %i[overview place winners]

    # GET /moderate/year-end?year=2026&category=avian
    def show
      respond_to do |format|
        format.html { render html: nil, layout: true }
        format.json do
          picks = YearEnd.picks_by_category(year)
          statuses = YearEndStatus.where(year: year).includes(:user).index_by(&:category)
          top_counts = YearEndEntry.where(year: year).where.not(rank: nil).group(:category).count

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
    # Star or unstar a pick as a possible, or save its note. Removing a
    # ranked pick takes it out of the top list too.
    def entry
      cat = editable_category
      topic_id = params.require(:topic_id).to_i
      ensure_pick!(cat, topic_id)
      existing = YearEndEntry.for_category(year, cat.key).find_by(topic_id: topic_id)

      if params[:state] == "none"
        existing&.destroy!
        compact_ranks!(cat)
      else
        row =
          existing ||
            YearEndEntry.new(year: year, category: cat.key, topic_id: topic_id, user: current_user)
        row.user = current_user
        row.note = params[:note].to_s.strip.presence if params.key?(:note)
        return render_json_error(row.errors.full_messages.first, status: 422) if !row.valid?
        row.save!
      end

      render json: category_json(cat)
    end

    # PUT /moderate/year-end/order  topic_ids[]=…
    # The ranked top list, best first. Anything ranked before and missing
    # from the new list goes back to being a possible.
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
        scope = YearEndEntry.for_category(year, cat.key)
        scope.where.not(topic_id: topic_ids).update_all(rank: nil, place: nil)
        topic_ids.each_with_index do |topic_id, index|
          row =
            scope.find_by(topic_id: topic_id) ||
              YearEndEntry.new(year: year, category: cat.key, topic_id: topic_id)
          row.user = current_user if row.new_record? || row.rank != index + 1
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
        YearEndStatus.where(year: year, category: cat.key).destroy_all
      else
        status = YearEndStatus.find_or_initialize_by(year: year, category: cat.key)
        status.update!(user: current_user, submitted_at: Time.zone.now)
      end

      render json: category_json(cat)
    end

    # GET /moderate/year-end/overview.json?year=2026
    # Admin only: every category's ranked list with what's needed to choose
    # winners — each photographer's picks and critiques for the year, and
    # which other lists they're on (only one award per person).
    def overview
      respond_to do |format|
        format.html { render html: nil, layout: true }
        format.json do
          entries =
            YearEndEntry
              .where(year: year)
              .where.not(rank: nil)
              .includes(:user, topic: %i[user image_upload])
              .order(:rank)
              .to_a
              .select { |entry| entry.topic.present? }
          user_ids = entries.map { |entry| entry.topic.user_id }.uniq
          activity = YearEnd.activity(year, user_ids)
          by_photographer = entries.group_by { |entry| entry.topic.user_id }
          statuses = YearEndStatus.where(year: year).includes(:user).index_by(&:category)
          by_category = entries.group_by(&:category)

          render json: {
                   year: year,
                   window: window_json,
                   categories:
                     YearEnd.categories.map do |cat|
                       {
                         key: cat.key,
                         label: cat.label,
                         submitted: status_json(statuses[cat.key]),
                         entries:
                           (by_category[cat.key] || []).map do |entry|
                             others =
                               by_photographer[entry.topic.user_id].reject do |other|
                                 other.category == cat.key
                               end
                             entry_json(entry, entry.topic).merge(
                               activity: activity[entry.topic.user_id],
                               also_in:
                                 others.map do |other|
                                   {
                                     category: other.category,
                                     topic_id: other.topic_id,
                                     rank: other.rank,
                                     place: other.place,
                                     title: other.topic.title,
                                   }
                                 end,
                             )
                           end,
                       }
                     end,
                 }
        end
      end
    end

    # PUT /moderate/year-end/place  place=1|2|3 (blank clears)
    def place
      cat = category_param!
      entry =
        YearEndEntry
          .for_category(year, cat.key)
          .where.not(rank: nil)
          .find_by(topic_id: params.require(:topic_id).to_i)
      raise Discourse::NotFound if entry.nil?

      place = params[:place].presence&.to_i
      raise Discourse::InvalidParameters.new(:place) if place && !YearEnd::PLACES.key?(place)

      YearEndEntry.transaction do
        if place
          YearEndEntry
            .for_category(year, cat.key)
            .where(place: place)
            .where.not(id: entry.id)
            .update_all(place: nil)
        end
        entry.update!(place: place)
      end

      render json: { topic_id: entry.topic_id, category: cat.key, place: entry.place }
    end

    # GET /moderate/year-end/winners.json?year=2026
    def winners
      render json: { title: YearEnd.winners_title(year), raw: YearEnd.winners_markdown(year) }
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

    # Only the category's own picks for the year can go on its list.
    def ensure_pick!(cat, *topic_ids)
      allowed = YearEnd.picks(year, cat).map(&:id)
      raise Discourse::InvalidParameters.new(:topic_id) if (topic_ids - allowed).any?
    end

    # Unranking from the middle leaves a gap; close it so ranks stay 1..n.
    def compact_ranks!(cat)
      YearEndEntry
        .for_category(year, cat.key)
        .ranked
        .each_with_index do |row, index|
          row.update_column(:rank, index + 1) if row.rank != index + 1
        end
    end

    def status_json(status)
      status && { username: status.user&.username, submitted_at: status.submitted_at }
    end

    def category_json(cat, picks_by_category = nil)
      topics = picks_by_category ? picks_by_category[cat.key] : YearEnd.picks(year, cat)
      entries = YearEndEntry.for_category(year, cat.key).includes(:user).index_by(&:topic_id)
      activity = YearEnd.activity(year, topics.map(&:user_id).uniq)
      pickers = YearEnd.pickers(topics.map(&:id))
      status = YearEndStatus.find_by(year: year, category: cat.key)

      {
        key: cat.key,
        label: cat.label,
        can_edit: YearEnd.can_edit?(current_user, cat),
        submitted: status_json(status),
        picks:
          topics.map do |topic|
            entry_json(entries[topic.id], topic).merge(
              picked_by: pickers[topic.id],
              activity: activity[topic.user_id],
            )
          end,
      }
    end

    def entry_json(entry, topic)
      {
        topic_id: topic.id,
        title: topic.title,
        url: topic.relative_url,
        image_url: topic.image_url,
        created_at: topic.created_at,
        username: topic.user&.username,
        name: topic.user&.name,
        avatar_template: topic.user&.avatar_template,
        starred: entry.present?,
        rank: entry&.rank,
        place: entry&.place,
        note: entry&.note,
        updated_by: entry&.user&.username,
      }
    end
  end
end
