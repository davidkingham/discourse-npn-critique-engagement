# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # Sends people who open the topic the Editors' Picks page replaced to that
  # page. Clearing the setting brings the topic back.
  module TopicsControllerExtension
    def show
      replaced_id = SiteSetting.npn_editors_picks_replaced_topic_id
      if SiteSetting.npn_critique_engagement_enabled && replaced_id.positive? &&
           !request.format&.json? && (params[:topic_id] || params[:id]).to_s == replaced_id.to_s
        # Temporary, because browsers keep a permanent redirect after the
        # setting is cleared.
        return redirect_to path("/editors-picks"), status: :found
      end

      super
    end
  end
end
