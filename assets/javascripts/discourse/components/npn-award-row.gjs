import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import { awardReactionIds, currentAwardId, showsAwardRow } from "../lib/awards";
import NpnAwardChips from "./npn-award-chips";

// "Helpful critique?" — the awards, asked for under the critique itself.
//
// The post-menu award button waits to be noticed, and a reader who has just
// finished a good critique has no reason to go looking for it. This row
// puts the question where the reading ends: directly under a substantive
// critique, with the awards one tap away and no modal in between.
//
// Where it appears is decided by `showsAwardRow`, which the post-menu
// button reads too so the two never sit on the same post.
export default class NpnAwardRow extends Component {
  @service a11y;
  @service currentUser;
  @service site;
  @service siteSettings;

  get post() {
    return this.args.outletArgs?.post ?? this.args.post;
  }

  get given() {
    return currentAwardId(this.post, awardReactionIds(this.siteSettings));
  }

  get shown() {
    return showsAwardRow(this.post, {
      siteSettings: this.siteSettings,
      site: this.site,
      currentUser: this.currentUser,
    });
  }

  get message() {
    return i18n(
      `npn_critique_engagement.awards.row.${this.given ? "given" : "ask"}`
    );
  }

  // For a member who has the page read aloud.
  @action
  awardChanged() {
    this.a11y.announce(
      this.given
        ? this.message
        : i18n("npn_critique_engagement.awards.taken_back")
    );
  }

  <template>
    {{#if this.shown}}
      <div
        class="npn-award-row {{if this.given '--given'}}"
        role="group"
        aria-label={{this.message}}
      >
        <span class="npn-award-row__message">
          {{dIcon "award"}}
          {{this.message}}
        </span>
        <NpnAwardChips @post={{this.post}} @onChanged={{this.awardChanged}} />
      </div>
    {{/if}}
  </template>
}
