import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import KeyValueStore from "discourse/lib/key-value-store";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dEmoji from "discourse/ui-kit/helpers/d-emoji";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  AwardFailure,
  awardMenu,
  canChangeAward,
  critiqueLength,
  toggleAward,
} from "../lib/awards";
import pressOnce from "../lib/press-once";

const STORE_NAMESPACE = "npn_critique_";

// "You reworked this image. Whose critique helped you get there?"
//
// A reworked image is the proof that a critique landed, and the one moment
// the photographer knows exactly who to thank. The award made for that —
// the one only they can give — was given zero times before anything asked
// for it. This asks, above the posts of the photographer's own reworked
// topic, with every critic in the thread one tap away.
//
// The server decides whether to ask at all (`npn_critique_rework_prompt`
// on the topic: reworked, viewer is the photographer, not yet answered).
// This component lists the critics and gives the award. It keeps showing
// after an award is given so several critics can be thanked, and is gone on
// the next visit because the question has then been answered.
//
// As in NpnAwardChips, a chip stays the same button while the award is saved, so
// that the keyboard stays on it.
export default class NpnReworkPrompt extends Component {
  @service a11y;
  @service appEvents;
  @service currentUser;
  @service siteSettings;

  @tracked dismissed = false;
  @tracked savingPostId = null;
  @tracked failure;

  store = new KeyValueStore(STORE_NAMESPACE);

  // Decided once, when the topic opens, so dismissing for good and merely
  // having dismissed earlier look the same.
  dismissedBefore = !!this.store.get(this.storeKey);

  get topic() {
    return this.args.topic;
  }

  get storeKey() {
    return `rework-prompt-dismissed-${this.topic?.id}`;
  }

  // The award only the photographer can give — the first one, should an
  // admin ever configure more.
  get award() {
    return awardMenu(this.siteSettings).find((award) => award.ownerOnly);
  }

  // One entry per critic, pointing at the critique of theirs that said the
  // most. Built from the posts the topic has loaded, which for all but the
  // longest threads is every one.
  get critics() {
    const award = this.award;
    const ownerId = this.currentUser?.id;
    const best = new Map();

    for (const post of this.topic?.postStream?.posts ?? []) {
      if (
        post.post_number <= 1 ||
        post.post_type !== 1 ||
        post.user_id === ownerId ||
        post.deleted_at ||
        !(post.user_id > 0)
      ) {
        continue;
      }

      const given = post.current_user_reaction?.id === award.id;
      if (!given && !canChangeAward(post)) {
        continue;
      }

      const length = critiqueLength(post.cooked);
      const current = best.get(post.user_id);
      // A critique already awarded stays the one shown for that critic.
      if (!current || (!current.given && (given || length > current.length))) {
        best.set(post.user_id, { post, length, given });
      }
    }

    return [...best.values()]
      .sort((a, b) => a.post.post_number - b.post.post_number)
      .map(({ post, given }) => {
        const name = post.name || post.username;
        return {
          post,
          name,
          given,
          key: post.user_id,
          locked: !canChangeAward(post),
          title: i18n(
            `npn_critique_engagement.awards.rework.${given ? "remove" : "give"}`,
            { name, award: award.label }
          ),
        };
      });
  }

  get shown() {
    return (
      !this.dismissed &&
      !this.dismissedBefore &&
      !!this.topic?.npn_critique_rework_prompt &&
      !!this.siteSettings.npn_critique_rework_prompt_enabled &&
      !!this.award &&
      this.critics.length > 0
    );
  }

  get hint() {
    return i18n("npn_critique_engagement.awards.rework.hint", {
      award: this.award.label,
    });
  }

  @action
  async toggle(critic) {
    if (this.savingPostId !== null || critic.locked) {
      return;
    }

    this.savingPostId = critic.post.id;
    this.failure = null;

    try {
      const { current_user_reaction } = await toggleAward(
        critic.post,
        this.award.id,
        this.appEvents
      );
      this.a11y.announce(
        current_user_reaction?.id === this.award.id
          ? i18n("npn_critique_engagement.awards.prompt.given", {
              name: critic.name,
            })
          : i18n("npn_critique_engagement.awards.taken_back")
      );
    } catch (error) {
      this.failure = new AwardFailure(error, critic.post);
    } finally {
      this.savingPostId = null;
    }
  }

  @action
  dismiss() {
    this.store.set({ key: this.storeKey, value: "1" });
    this.dismissed = true;
  }

  <template>
    {{#if this.shown}}
      <div class="npn-rework-prompt" role="group">
        <div class="npn-rework-prompt__header">
          {{dEmoji this.award.id}}
          <div class="npn-rework-prompt__text">
            <p class="npn-rework-prompt__message">
              {{i18n "npn_critique_engagement.awards.rework.ask"}}
            </p>
            <p class="npn-rework-prompt__hint">{{this.hint}}</p>
          </div>
          <DButton
            @action={{this.dismiss}}
            @label="npn_critique_engagement.awards.rework.dismiss"
            class="btn-transparent npn-rework-prompt__dismiss"
          />
        </div>

        <ul class="npn-award-chips npn-rework-prompt__critics">
          {{#each this.critics key="key" as |critic|}}
            <li>
              <DButton
                class={{dConcatClass
                  "npn-award-chips__award"
                  (if critic.given "--given")
                  (if this.savingPostId "disabled")
                }}
                data-post-id={{critic.post.id}}
                aria-pressed={{if critic.given "true" "false"}}
                @action={{fn this.toggle critic}}
                @disabled={{critic.locked}}
                @translatedTitle={{critic.title}}
                {{on "keydown" pressOnce capture=true}}
              >
                <span class="npn-award-chips__label">{{critic.name}}</span>
                {{#if critic.given}}
                  {{dIcon "check"}}
                {{/if}}
              </DButton>
            </li>
          {{/each}}
        </ul>

        {{#if this.failure.message}}
          <p class="npn-award-chips__note --error" role="alert">
            {{this.failure.message}}
          </p>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
