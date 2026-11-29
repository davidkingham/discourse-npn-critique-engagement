import { withPluginApi } from "discourse/lib/plugin-api";
import NpnAwardRow from "../components/npn-award-row";

// Renders the "Helpful critique?" award row directly under a post's text.
// The row decides for itself whether a given post is a critique worth
// asking about; this only declines to register anything when the feature
// is off or the viewer is anonymous and could not give an award anyway.
export default {
  name: "npn-award-row",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");

    if (
      !siteSettings.npn_critique_engagement_enabled ||
      !siteSettings.npn_critique_award_row_enabled ||
      !siteSettings.discourse_reactions_enabled ||
      !parseInt(siteSettings.npn_critique_category, 10)
    ) {
      return;
    }

    withPluginApi((api) => {
      if (!api.getCurrentUser()) {
        return;
      }

      // `post-content-cooked-html` wraps the post body, so this lands
      // between the text and the post menu.
      api.renderAfterWrapperOutlet("post-content-cooked-html", NpnAwardRow);
    });
  },
};
