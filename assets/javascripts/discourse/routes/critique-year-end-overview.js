import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class CritiqueYearEndOverviewRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  queryParams = {
    year: { refreshModel: true },
  };

  beforeModel() {
    if (
      !this.siteSettings.npn_critique_engagement_enabled ||
      !this.currentUser?.admin
    ) {
      this.router.replaceWith("discovery.latest");
    }
  }

  model(params) {
    const data = {};
    if (params.year) {
      data.year = params.year;
    }
    return ajax("/moderate/year-end/overview.json", { data });
  }

  titleToken() {
    return i18n("npn_critique_engagement.year_end.overview_title");
  }
}
