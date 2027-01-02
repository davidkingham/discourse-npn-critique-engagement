import Component from "@glimmer/component";
import { array } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const PLUGIN_ID = "discourse-npn-critique-engagement";

// Opens the page that shows what would happen. The server refuses the same
// accounts, and everybody who isn't an administrator.
export default class NpnCloseAccountButton extends Component {
  static shouldRender({ model }, { siteSettings, currentUser }) {
    return (
      siteSettings.npn_critique_engagement_enabled &&
      currentUser?.admin &&
      model.id > 0 &&
      model.id !== currentUser.id &&
      !model.admin &&
      !model.moderator
    );
  }

  <template>
    <LinkTo
      class="btn btn-danger npn-close-account-button"
      @models={{array PLUGIN_ID @model.id}}
      @route="adminPlugins.show.discourse-npn-critique-engagement-close-account"
    >
      {{dIcon "user-xmark"}}
      {{i18n "npn_critique_engagement.admin.close_account.button"}}
    </LinkTo>
  </template>
}
