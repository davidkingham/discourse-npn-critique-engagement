# frozen_string_literal: true

require_relative "../../../lib/discourse_npn_critique_engagement/editors_picks_gallery"

module DiscourseNpnCritiqueEngagement
  # The public Editors' Picks gallery. Separate from EditorsPicksController,
  # the moderators' weekly review queue.
  class EditorsPicksGalleryController < ::ApplicationController
    requires_plugin DiscourseNpnCritiqueEngagement::PLUGIN_NAME
    skip_before_action :check_xhr

    # GET /editors-picks and /editors-picks/:year
    def show
      year = params[:year]&.to_i || EditorsPicksGallery.published_years.first
      @gallery = EditorsPicksGallery.page(year, guardian)
      raise Discourse::NotFound if @gallery.nil?

      respond_to do |format|
        format.html do
          @title = I18n.t("npn_critique_engagement.editors_picks_gallery.title", year: year)
          @description_meta =
            I18n.t("npn_critique_engagement.editors_picks_gallery.meta_description", year: year)
          canonical_url "#{Discourse.base_url}/editors-picks/#{year}"
          store_preloaded("npn_editors_picks", MultiJson.dump(@gallery))
          render :show
        end
        format.json { render json: @gallery }
      end
    end
  end
end
