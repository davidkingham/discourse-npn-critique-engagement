import Component from "@glimmer/component";
import { service } from "@ember/service";
import NpnAwardPrompt from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-award-prompt";

// The reply composer, when it is answering one particular post. The prompt
// itself decides whether that post is a critique the viewer can award.
//
// Desktop only: on a phone the editor slides up over the composer fields
// the moment it takes focus, which would hide the prompt exactly while the
// photographer is writing their thanks. The phone gets it below the editor
// instead — see the composer-after-composer-editor connector.
export default class NpnAwardPromptConnector extends Component {
  @service site;

  get post() {
    const model = this.args.outletArgs.model;
    return !this.site.mobileView && model?.replyingToTopic ? model.post : null;
  }

  <template>
    {{#if this.post}}
      <NpnAwardPrompt @post={{this.post}} />
    {{/if}}
  </template>
}
