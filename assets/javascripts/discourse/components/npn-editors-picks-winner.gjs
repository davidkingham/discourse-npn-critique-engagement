import Component from "@glimmer/component";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import NpnGalleryImage from "./npn-gallery-image";

const PREFIX = "npn_critique_engagement.editors_picks_gallery";

export default class NpnEditorsPicksWinner extends Component {
  get winner() {
    return this.args.winner;
  }

  get placeLabel() {
    return i18n(`${PREFIX}.places.${this.winner.place}`);
  }

  get photographer() {
    return this.winner.photographer ?? i18n(`${PREFIX}.former_member`);
  }

  get missingImageNote() {
    if (this.winner.members_only) {
      return i18n(`${PREFIX}.members_only`);
    }
    if (!this.winner.photographer) {
      return i18n(`${PREFIX}.former_member_image`);
    }
  }

  get isFirst() {
    return this.winner.place === 1;
  }

  <template>
    <figure
      class={{dConcatClass
        "npn-editors-picks-winner"
        (if this.isFirst "--first-place")
      }}
    >
      {{#if this.winner.image}}
        <NpnGalleryImage
          @alt={{i18n
            "npn_critique_engagement.editors_picks_gallery.caption"
            title=this.winner.title
            photographer=this.photographer
          }}
          @eager={{@eager}}
          @image={{this.winner.image}}
          @maxWidth={{if this.isFirst 1100 550}}
          @url={{this.winner.url}}
        />
      {{else if this.missingImageNote}}
        <p class="npn-editors-picks-winner__note">{{this.missingImageNote}}</p>
      {{/if}}

      <figcaption class="npn-editors-picks-winner__caption">
        <span class="npn-editors-picks-winner__place">{{this.placeLabel}}</span>
        {{#if this.winner.title}}
          <span class="npn-editors-picks-winner__title">
            {{#if this.winner.url}}
              <a href={{this.winner.url}}>{{this.winner.title}}</a>
            {{else}}
              {{this.winner.title}}
            {{/if}}
          </span>
        {{/if}}
        <span class="npn-editors-picks-winner__photographer">
          {{#if this.winner.username}}
            <a
              href="/u/{{this.winner.username}}"
              data-user-card={{this.winner.username}}
            >{{this.photographer}}</a>
          {{else}}
            {{this.photographer}}
          {{/if}}
        </span>
        {{#if this.winner.challenge_title}}
          <span class="npn-editors-picks-winner__theme">
            {{i18n
              "npn_critique_engagement.editors_picks_gallery.challenge_theme"
              title=this.winner.challenge_title
            }}
          </span>
        {{/if}}
      </figcaption>
    </figure>
  </template>
}
