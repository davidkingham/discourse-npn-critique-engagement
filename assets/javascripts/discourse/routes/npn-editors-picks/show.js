import { ajax } from "discourse/lib/ajax";
import PreloadStore from "discourse/lib/preload-store";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";
import { markAnnouncementSeen } from "../../lib/picks-announcement";

export default class NpnEditorsPicksShowRoute extends DiscourseRoute {
  model({ year }) {
    return PreloadStore.getAndRemove("npn_editors_picks", () =>
      ajax(`/editors-picks/${encodeURIComponent(year)}.json`)
    );
  }

  afterModel(model) {
    if (!model.draft) {
      markAnnouncementSeen(model.year);
    }
  }

  titleToken() {
    return i18n("npn_critique_engagement.editors_picks_gallery.title", {
      year: this.currentModel?.year,
    });
  }
}
