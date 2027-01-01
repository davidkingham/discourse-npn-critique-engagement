import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import {
  announcementSeen,
  markAnnouncementSeen,
} from "../lib/picks-announcement";

const BURSTS = [1, 2, 3, 4, 5];
const RAYS = Array.from({ length: 16 }, (_, index) => index * 22.5);

const Fireworks = <template>
  <span class="npn-picks-announcement__sky" aria-hidden="true">
    {{#each BURSTS as |burst|}}
      <svg
        class={{concat "npn-picks-announcement__burst --burst-" burst}}
        viewBox="-50 -50 100 100"
      >
        {{#each RAYS as |angle|}}
          <line
            x1="8"
            x2="46"
            y1="0"
            y2="0"
            pathLength="100"
            transform="rotate({{angle}})"
          />
        {{/each}}
      </svg>
    {{/each}}
  </span>
</template>;

// Announces a newly published year of Editors' Picks on every page. It goes
// away for good once someone opens the winners or closes it.
export default class NpnPicksAnnouncement extends Component {
  @service router;
  @service site;

  @tracked dismissed = false;

  get announcement() {
    return this.site.npn_editors_picks_announcement;
  }

  // Reading the route first checks again after every page change, when the
  // year's own page may have marked this as seen.
  get shown() {
    const routeName = this.router.currentRouteName;
    return (
      this.announcement &&
      !this.dismissed &&
      !routeName?.startsWith("admin") &&
      !announcementSeen(this.announcement.year)
    );
  }

  @action
  dismiss() {
    markAnnouncementSeen(this.announcement.year);
    this.dismissed = true;
  }

  <template>
    {{#if this.shown}}
      <aside
        class="npn-picks-announcement"
        aria-label={{i18n
          "npn_critique_engagement.picks_announcement.title"
          year=this.announcement.year
        }}
      >
        <Fireworks />
        <LinkTo
          @route="npn-editors-picks.show"
          @model={{this.announcement.year}}
          class="npn-picks-announcement__link"
        >
          <span class="npn-picks-announcement__text">
            <span class="npn-picks-announcement__greeting">
              {{i18n "npn_critique_engagement.picks_announcement.greeting"}}
            </span>
            <span class="npn-picks-announcement__title">
              {{i18n
                "npn_critique_engagement.picks_announcement.title"
                year=this.announcement.year
              }}
            </span>
            <span class="npn-picks-announcement__action">
              {{i18n "npn_critique_engagement.picks_announcement.action"}}
            </span>
          </span>
          <span class="npn-picks-announcement__prints">
            {{#each this.announcement.photos as |src index|}}
              <span
                class="npn-picks-announcement__print"
                style={{trustHTML (concat "--print: " index)}}
              >
                <img src={{src}} alt="" width="300" height="300" />
              </span>
            {{/each}}
          </span>
        </LinkTo>
        <DButton
          class="btn-transparent npn-picks-announcement__close"
          @action={{this.dismiss}}
          @icon="xmark"
          @title="npn_critique_engagement.picks_announcement.close"
        />
      </aside>
    {{/if}}
  </template>
}
