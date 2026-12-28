import { LinkTo } from "@ember/routing";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default <template>
  {{#if @outletArgs.model.npn_editors_picks_year}}
    <div class="npn-editors-picks-banner">
      {{dIcon "trophy"}}
      <LinkTo
        @route="npn-editors-picks.show"
        @model={{@outletArgs.model.npn_editors_picks_year}}
      >
        {{i18n
          "npn_critique_engagement.editors_picks_gallery.topic_banner"
          year=@outletArgs.model.npn_editors_picks_year
        }}
      </LinkTo>
    </div>
  {{/if}}
</template>
