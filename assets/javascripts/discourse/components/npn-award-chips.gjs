import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dEmoji from "discourse/ui-kit/helpers/d-emoji";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  AwardFailure,
  awardMenu,
  awardReactionIds,
  awardReplacesReaction,
  canChangeAward,
  currentAwardId,
  isTopicOwner,
  toggleAward,
} from "../lib/awards";
import pressOnce from "../lib/press-once";

// The awards as a row of one-tap chips: tap to give, tap the given one to
// take it back. Shared by the two places that ask for an award outright —
// the strip in the reply composer and the row under a critique — so both
// offer the same awards, warn about the same things and fail the same way.
//
// A chip stays the same button through a tap, and only looks off while the
// award is saved: a browser takes the keyboard away from a button that is
// replaced or turned off, and the member would be back at the top of the page.
//
// Owner-only awards are offered to the photographer alone, as in the modal.
// @onChanged, if given, is called with the post once a tap has been saved.
export default class NpnAwardChips extends Component {
  @service appEvents;
  @service currentUser;
  @service siteSettings;

  // The reply composer can move on to another critique before an award is
  // saved, so both belong to the post that was pressed.
  @tracked savingPost = null;
  @tracked failure;

  get saving() {
    return this.savingPost === this.args.post;
  }

  get failureMessage() {
    return this.failure?.post === this.args.post ? this.failure.message : null;
  }

  get awardIds() {
    return awardReactionIds(this.siteSettings);
  }

  get awards() {
    const given = currentAwardId(this.args.post, this.awardIds);
    const isOwner = isTopicOwner(this.args.post, this.currentUser);

    return awardMenu(this.siteSettings)
      .filter((award) => !award.ownerOnly || isOwner)
      .map((award) => ({
        ...award,
        given: award.id === given,
        title: award.description || award.label,
      }));
  }

  get locked() {
    return !canChangeAward(this.args.post);
  }

  // Say so before a like quietly disappears.
  get replacesReaction() {
    return !this.locked && awardReplacesReaction(this.args.post, this.awardIds);
  }

  @action
  async toggle(award) {
    if (this.saving || this.locked) {
      return;
    }

    const { post } = this.args;
    this.savingPost = post;
    this.failure = null;

    try {
      await toggleAward(post, award.id, this.appEvents);
      this.args.onChanged?.(post);
    } catch (error) {
      this.failure = new AwardFailure(error, post);
    } finally {
      if (this.savingPost === post) {
        this.savingPost = null;
      }
    }
  }

  <template>
    <ul class="npn-award-chips">
      {{#each this.awards key="id" as |award|}}
        <li>
          <DButton
            class={{dConcatClass
              "npn-award-chips__award"
              (if award.given "--given")
              (if this.saving "disabled")
            }}
            data-award={{award.id}}
            aria-pressed={{if award.given "true" "false"}}
            @action={{fn this.toggle award}}
            @disabled={{this.locked}}
            @translatedTitle={{award.title}}
            {{on "keydown" pressOnce capture=true}}
          >
            {{dEmoji award.id}}
            <span class="npn-award-chips__label">{{award.label}}</span>
            {{#if award.given}}
              {{dIcon "check"}}
            {{/if}}
          </DButton>
        </li>
      {{/each}}
    </ul>

    {{#if this.replacesReaction}}
      <p class="npn-award-chips__note">
        {{i18n "npn_critique_engagement.awards.prompt.replaces_reaction"}}
      </p>
    {{/if}}

    {{#if this.failureMessage}}
      <p class="npn-award-chips__note --error" role="alert">
        {{this.failureMessage}}
      </p>
    {{/if}}
  </template>
}
