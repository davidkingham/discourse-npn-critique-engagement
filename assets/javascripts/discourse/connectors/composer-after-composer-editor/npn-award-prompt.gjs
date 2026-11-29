import Component from "@glimmer/component";
import { service } from "@ember/service";
import NpnAwardPrompt from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-award-prompt";

// The phone's place for the composer award prompt: below the editor, where
// it stays in view while the photographer types. Desktop shows it above the
// editor through the composer-fields connector.
export default class NpnAwardPromptMobileConnector extends Component {
  @service site;

  get post() {
    const model = this.args.outletArgs.model;
    return this.site.mobileView && model?.replyingToTopic ? model.post : null;
  }

  <template>
    {{#if this.post}}
      <NpnAwardPrompt @post={{this.post}} />
    {{/if}}
  </template>
}
