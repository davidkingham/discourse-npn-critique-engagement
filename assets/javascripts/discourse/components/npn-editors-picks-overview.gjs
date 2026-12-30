import { LinkTo } from "@ember/routing";
import { i18n } from "discourse-i18n";
import NpnGalleryImage from "./npn-gallery-image";

export default <template>
  <section class="npn-editors-picks-overview">
    <header>
      <h1>
        {{i18n "npn_critique_engagement.editors_picks_gallery.overview_title"}}
      </h1>
      <p class="npn-editors-picks-overview__description">
        {{i18n
          "npn_critique_engagement.editors_picks_gallery.overview_description"
        }}
        {{#if @model.criteria_url}}
          <a href={{@model.criteria_url}}>
            {{i18n "npn_critique_engagement.editors_picks_gallery.criteria"}}
          </a>
        {{/if}}
      </p>
    </header>

    <section class="npn-editors-picks-overview__section">
      <div class="npn-editors-picks-overview__section-header">
        <h2>{{i18n "npn_critique_engagement.editors_picks_gallery.latest"}}</h2>
        <a href={{@model.all_picks_url}}>
          {{i18n "npn_critique_engagement.editors_picks_gallery.all_picks"}}
        </a>
      </div>
      <ul class="npn-editors-picks-overview__grid">
        {{#each @model.categories as |category|}}
          <li class="npn-editors-picks-overview__item">
            <h3 class="npn-editors-picks-overview__label">
              <a href={{category.url}}>{{category.label}}</a>
            </h3>
            {{#if category.pick.image}}
              <NpnGalleryImage
                @alt={{category.pick.title}}
                @image={{category.pick.image}}
                @maxWidth={{360}}
                @url={{category.pick.url}}
              />
              <span class="npn-editors-picks-overview__title">
                {{#if category.pick.url}}
                  <a href={{category.pick.url}}>{{category.pick.title}}</a>
                {{else}}
                  {{category.pick.title}}
                {{/if}}
              </span>
              <span class="npn-editors-picks-overview__photographer">
                {{category.pick.photographer}}
              </span>
            {{/if}}
            <a
              href={{category.url}}
              class="npn-editors-picks-overview__more"
              aria-label={{i18n
                "npn_critique_engagement.editors_picks_gallery.see_category_label"
                category=category.label
              }}
            >
              {{i18n
                "npn_critique_engagement.editors_picks_gallery.see_category"
              }}
            </a>
          </li>
        {{/each}}
      </ul>
    </section>

    <section class="npn-editors-picks-overview__section">
      <h2>{{i18n "npn_critique_engagement.editors_picks_gallery.yearly"}}</h2>
      <p class="npn-editors-picks-overview__description">
        {{i18n "npn_critique_engagement.editors_picks_gallery.description"}}
      </p>
      <ul class="npn-editors-picks-overview__grid">
        {{#each @model.years as |entry|}}
          <li class="npn-editors-picks-overview__item">
            <LinkTo
              @route="npn-editors-picks.show"
              @model={{entry.year}}
              class="npn-editors-picks-overview__year"
            >
              <span class="npn-editors-picks-overview__tiles">
                {{#each entry.tiles as |src|}}
                  <span class="npn-editors-picks-overview__tile">
                    <img
                      src={{src}}
                      alt=""
                      width="300"
                      height="300"
                      loading="lazy"
                    />
                  </span>
                {{/each}}
              </span>
              <span class="npn-editors-picks-overview__label">
                {{entry.year}}
                {{#if entry.draft}}
                  ({{i18n
                    "npn_critique_engagement.editors_picks_gallery.not_published"
                  }})
                {{/if}}
              </span>
            </LinkTo>
          </li>
        {{/each}}
      </ul>
      {{#if @model.archive_url}}
        <a href={{@model.archive_url}}>
          {{i18n "npn_critique_engagement.editors_picks_gallery.archive"}}
        </a>
      {{/if}}
    </section>
  </section>
</template>
