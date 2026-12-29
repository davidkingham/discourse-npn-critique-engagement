import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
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
  reactionCount,
  toggleAward,
} from "../lib/awards";
import pressOnce from "../lib/press-once";

// The "Give an award" modal behind the post-menu award button.
//
// Each award is named and explained here rather than left as a bare emoji
// in the reactions picker: which award fits a critique is a judgement the
// giver has to make, and they can only make it if they know what the
// awards mean.
export default class NpnAwardModal extends Component {
  @service a11y;
  @service appEvents;
  @service currentUser;
  @service siteSettings;

  @tracked saving = false;
  @tracked failure;

  get post() {
    return this.args.model.post;
  }

  get awardIds() {
    return awardReactionIds(this.siteSettings);
  }

  get isOwner() {
    return isTopicOwner(this.post, this.currentUser);
  }

  get awards() {
    const given = currentAwardId(this.post, this.awardIds);
    const canAct = this.canAct;
    const isOwner = this.isOwner;

    return awardMenu(this.siteSettings)
      .filter((award) => !award.ownerOnly || isOwner)
      .map((award) => {
        const isGiven = award.id === given;
        let title;

        if (!canAct) {
          title = i18n("npn_critique_engagement.awards.modal.locked");
        } else if (isGiven) {
          title = i18n("npn_critique_engagement.awards.modal.remove", {
            award: award.label,
          });
        } else {
          title = i18n("npn_critique_engagement.awards.modal.give", {
            award: award.label,
          });
        }

        return {
          ...award,
          title,
          given: isGiven,
          count: reactionCount(this.post, award.id),
        };
      });
  }

  // Reactions allow one reaction per member per post, so an award takes the
  // place of whatever that member already left. Say so up front rather than
  // let someone's like disappear without explanation.
  get replacesReaction() {
    return awardReplacesReaction(this.post, this.awardIds);
  }

  get canAct() {
    return canChangeAward(this.post);
  }

  get locked() {
    return !this.canAct;
  }

  @action
  async toggle(award) {
    if (this.saving || this.locked) {
      return;
    }

    this.saving = true;
    this.failure = null;

    try {
      const { current_user_reaction } = await toggleAward(
        this.post,
        award.id,
        this.appEvents
      );
      // The member may have closed it while the forum took its time. Another
      // window could be open by now.
      if (!this.isDestroying) {
        this.args.closeModal();
      }
      // For a member who has the page read aloud: the window just went away.
      this.a11y.announce(
        i18n(
          `npn_critique_engagement.awards.${current_user_reaction?.id === award.id ? "saved" : "taken_back"}`
        )
      );
    } catch (error) {
      this.failure = new AwardFailure(error, this.post);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DModal
      @closeModal={{@closeModal}}
      @title={{i18n "npn_critique_engagement.awards.modal.title"}}
      @flash={{this.failure.message}}
      class="npn-award-modal"
    >
      <:body>
        <p class="npn-award-modal__intro">
          {{i18n "npn_critique_engagement.awards.modal.intro"}}
        </p>

        {{#if this.canAct}}
          {{#if this.replacesReaction}}
            <p class="npn-award-modal__note">
              {{i18n "npn_critique_engagement.awards.modal.replaces_reaction"}}
            </p>
          {{/if}}
        {{else}}
          <p class="npn-award-modal__note">
            {{i18n "npn_critique_engagement.awards.modal.locked"}}
          </p>
        {{/if}}

        <ul class="npn-award-modal__list">
          {{#each this.awards key="id" as |award|}}
            <li class="npn-award-modal__item">
              <DButton
                class={{dConcatClass
                  "npn-award-modal__award"
                  "btn-flat"
                  (if award.given "--given")
                  (if this.saving "disabled")
                }}
                data-award={{award.id}}
                @action={{fn this.toggle award}}
                @disabled={{this.locked}}
                @translatedTitle={{award.title}}
                {{on "keydown" pressOnce capture=true}}
              >
                <span class="npn-award-modal__emoji">{{dEmoji award.id}}</span>
                <span class="npn-award-modal__text">
                  <span class="npn-award-modal__label">{{award.label}}</span>
                  {{#if award.description}}
                    <span
                      class="npn-award-modal__description"
                    >{{award.description}}</span>
                  {{/if}}
                  {{#if award.ownerOnly}}
                    <span class="npn-award-modal__owner-only">
                      {{i18n "npn_critique_engagement.awards.modal.owner_only"}}
                    </span>
                  {{/if}}
                </span>
                <span class="npn-award-modal__state">
                  {{#if award.given}}
                    {{dIcon "check"}}
                  {{/if}}
                  {{#if award.count}}
                    <span class="npn-award-modal__count">{{award.count}}</span>
                  {{/if}}
                </span>
              </DButton>
            </li>
          {{/each}}
        </ul>
      </:body>
      <:footer>
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
