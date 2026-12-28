import { withPluginApi } from "discourse/lib/plugin-api";
import DiscourseURL from "discourse/lib/url";

// The server redirects the replaced topic when it is opened directly. Links
// followed inside the app never ask the server for the page, so they are
// rewritten here.
export default {
  name: "npn-editors-picks-redirect",

  initialize() {
    withPluginApi((api) => {
      const siteSettings = api.container.lookup("service:site-settings");
      const topicId = siteSettings.npn_editors_picks_replaced_topic_id;

      if (siteSettings.npn_critique_engagement_enabled && topicId > 0) {
        DiscourseURL.rewrite(
          new RegExp(`^/t/(?:[^/]+/)?${topicId}(?:/.*)?$`),
          "/editors-picks"
        );
      }
    });
  },
};
