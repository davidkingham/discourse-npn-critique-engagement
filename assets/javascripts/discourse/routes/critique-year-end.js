import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class CritiqueYearEndRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  queryParams = {
    year: { refreshModel: true },
    category: { refreshModel: true },
  };

  beforeModel() {
    if (
      !this.siteSettings.npn_critique_engagement_enabled ||
      !this.currentUser?.staff
    ) {
      this.router.replaceWith("discovery.latest");
    }
  }

  model(params) {
    const data = {};
    if (params.year) {
      data.year = params.year;
    }
    if (params.category) {
      data.category = params.category;
    }
    return ajax("/moderate/year-end.json", { data });
  }

  titleToken() {
    return i18n("npn_critique_engagement.year_end.title");
  }
}
