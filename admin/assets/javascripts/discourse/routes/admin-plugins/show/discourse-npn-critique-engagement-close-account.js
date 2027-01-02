import Route from "@ember/routing/route";
import { ajax } from "discourse/lib/ajax";

export default class AdminPluginsShowNpnCritiqueEngagementCloseAccountRoute extends Route {
  async model({ user_id: userId }) {
    const data = await ajax(
      `/admin/plugins/critique-engagement/close-account/${userId}`
    );
    return { userId, ...data };
  }
}
