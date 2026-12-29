import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  awardMenu,
  awardReactionIds,
  canChangeAward,
  currentAwardId,
  inCritiqueCategory,
  isTopicOwner,
} from "../lib/awards";
import NpnAwardChips from "./npn-award-chips";

// The award prompt in the reply composer.
//
// Photographers on NPN thank a critic by writing back, not by pressing a
// button — which is why the award button in the post menu sees so little
// use from the one person whose award means the most. So the prompt meets
// them where the thanks already happens: while they are replying to a
// critique of their own photo, it asks whether that critique helped and
// lets them say so in one tap, no modal.
//
// Only the photographer sees it, only when replying to someone else's
// reply in the critique category, and only while an award can actually be
// given. Readers are asked under the critique itself — see NpnAwardRow.
//
// A tap saves the award on the spot, but the reply box stays open, so a
// photographer who only meant to give the award is left facing an empty
// reply and a Reply button that answers "Post can't be empty". Once an
// award is given here and nothing has been written, the prompt says it is
// saved, that no reply is needed, and offers to close the reply. An award
// given earlier doesn't count: a photographer who already gave it and now
// opens Reply has come to write.
export default class NpnAwardPrompt extends Component {
  @service a11y;
  @service capabilities;
  @service composer;
  @service currentUser;
  @service site;
  @service siteSettings;

  @tracked dismissed = false;

  // The post whose award was last changed from this prompt's chips. Kept
  // as an id, because the composer can move on to another reply while this
  // prompt stays in place.
  @tracked changedHere = null;

  get post() {
    return this.args.post;
  }

  get given() {
    return currentAwardId(this.post, awardReactionIds(this.siteSettings));
  }

  get shown() {
    const post = this.post;
    const settings = this.siteSettings;

    if (
      this.dismissed ||
      !post ||
      !settings.npn_critique_engagement_enabled ||
      !settings.npn_critique_award_prompt_enabled ||
      !settings.discourse_reactions_enabled
    ) {
      return false;
    }

    // The first post is the photo itself, and nobody awards their own
    // reply.
    if (post.post_number <= 1 || post.yours) {
      return false;
    }

    return (
      isTopicOwner(post, this.currentUser) &&
      inCritiqueCategory(post.topic, settings, this.site) &&
      // An award already given stays on show even once it is locked, so the
      // photographer can see they have thanked this critic.
      (canChangeAward(post) || !!this.given) &&
      awardMenu(settings).length > 0
    );
  }

  get name() {
    return this.post.name || this.post.username;
  }

  get message() {
    let key = "ask";
    if (this.nothingToPost) {
      key = "given_no_reply";
    } else if (this.given) {
      key = "given";
    }
    return i18n(`npn_critique_engagement.awards.prompt.${key}`, {
      name: this.name,
    });
  }

  // True when the award showing now was given from this reply, not before
  // it opened.
  get givenHere() {
    return !!this.given && this.changedHere === this.post.id;
  }

  // True once an award is given here while the reply box is still empty:
  // the moment the photographer may think the award still has to be
  // posted. Quotes don't count as writing, as in core's own length check.
  get nothingToPost() {
    const model = this.composer.model;
    return this.givenHere && !!model && !(model.replyLength > 0);
  }

  // The photographer starts in the writing box, so one who has the page read
  // aloud wouldn't learn that there is a question beside it.
  @action
  askAloud() {
    if (!this.given) {
      this.a11y.announce(this.message);
    }
  }

  @action
  awardChanged(post) {
    this.changedHere = post.id;
    if (post === this.post) {
      this.a11y.announce(
        this.given
          ? this.message
          : i18n("npn_critique_engagement.awards.taken_back")
      );
    }
  }

  @action
  dismiss() {
    this.keepKeyboardInReply();
    this.dismissed = true;
  }

  // The button that hides the prompt goes with it, and the keyboard would be
  // back at the top of the page. It goes on to the writing box. With a touch
  // screen that would open the on-screen keyboard, so there it goes to the heading
  // of the reply.
  keepKeyboardInReply() {
    const { activeElement } = document;
    if (
      activeElement === document.body ||
      activeElement?.closest(".npn-award-prompt")
    ) {
      const { touchFirst } = this.capabilities;
      const target = document.querySelector(
        `#reply-control ${touchFirst ? ".action-title" : ".d-editor-input"}`
      );
      if (touchFirst && target) {
        target.tabIndex = -1;
      }
      target?.focus({ preventScroll: true });
    }
  }

  // Closing an empty reply discards nothing. If anything was typed after
  // all, core asks before it throws the draft away.
  @action
  closeReply() {
    return this.composer.cancelComposer();
  }

  <template>
    {{#if this.shown}}
      <div
        class="npn-award-prompt"
        role="group"
        aria-label={{this.message}}
        {{didInsert this.askAloud}}
        {{didUpdate this.askAloud this.post.id}}
      >
        <div class="npn-award-prompt__header">
          {{dIcon "award"}}
          <p class="npn-award-prompt__message">{{this.message}}</p>
          <DButton
            @action={{this.dismiss}}
            @icon="xmark"
            @ariaLabel="npn_critique_engagement.awards.prompt.dismiss"
            class="btn-transparent npn-award-prompt__dismiss"
          />
        </div>

        <div class="npn-award-prompt__actions">
          <NpnAwardChips @post={{this.post}} @onChanged={{this.awardChanged}} />

          {{#if this.nothingToPost}}
            <DButton
              @action={{this.closeReply}}
              @label="npn_critique_engagement.awards.prompt.close_reply"
              class="btn-default btn-small npn-award-prompt__close-reply"
            />
          {{/if}}
        </div>
      </div>
    {{/if}}
  </template>
}
