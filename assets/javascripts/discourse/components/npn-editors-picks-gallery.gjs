import Component from "@glimmer/component";
import { concat, hash } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import getURL from "discourse/lib/get-url";
import { eq } from "discourse/truth-helpers";
import DDecoratedHtml from "discourse/ui-kit/d-decorated-html";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import NpnEditorsPicksWinner from "./npn-editors-picks-winner";
import NpnGalleryImage from "./npn-gallery-image";

export default class NpnEditorsPicksGallery extends Component {
  get weeklyPicksUrl() {
    const query = `tag:${this.args.model.weekly_tag} order:created`;
    return getURL(`/filter?q=${encodeURIComponent(query)}`);
  }

  get firstCategoryId() {
    return this.args.model.categories[0]?.id;
  }

  <template>
    <section class="npn-editors-picks-gallery">
      {{#if @model.draft}}
        <div class="alert alert-info npn-editors-picks-gallery__draft">
          {{i18n "npn_critique_engagement.editors_picks_gallery.draft"}}
          <LinkTo
            @route="critique-year-end-overview"
            @query={{hash year=@model.year}}
          >
            {{i18n
              "npn_critique_engagement.editors_picks_gallery.publish_link"
            }}
          </LinkTo>
        </div>
      {{/if}}

      <header class="npn-editors-picks-gallery__header">
        <h1 class="npn-editors-picks-gallery__title">
          {{i18n
            "npn_critique_engagement.editors_picks_gallery.title"
            year=@model.year
          }}
        </h1>
        <p class="npn-editors-picks-gallery__description">
          {{i18n "npn_critique_engagement.editors_picks_gallery.description"}}
        </p>
        <nav
          class="npn-editors-picks-gallery__years"
          aria-label={{i18n
            "npn_critique_engagement.editors_picks_gallery.years"
          }}
        >
          {{#each @model.years as |year|}}
            <LinkTo
              @route="npn-editors-picks.show"
              @model={{year}}
              class={{dConcatClass
                "btn npn-editors-picks-gallery__year"
                (if (eq year @model.year) "btn-primary" "btn-default")
              }}
              aria-current={{if (eq year @model.year) "page"}}
            >{{year}}</LinkTo>
          {{/each}}
        </nav>
      </header>

      {{#if @model.intro}}
        <DDecoratedHtml
          @className="cooked npn-editors-picks-gallery__intro"
          @html={{trustHTML @model.intro}}
        />
      {{/if}}

      {{#if @model.categories.length}}
        <nav
          class="npn-editors-picks-gallery__categories"
          aria-label={{i18n
            "npn_critique_engagement.editors_picks_gallery.categories"
          }}
        >
          {{#each @model.categories as |category|}}
            <a href={{concat "#" category.id}}>{{category.label}}</a>
          {{/each}}
          {{#if @model.recognition}}
            <a href="#recognition">{{@model.recognition.heading}}</a>
          {{/if}}
        </nav>
      {{else}}
        <p>{{i18n
            "npn_critique_engagement.editors_picks_gallery.no_winners"
          }}</p>
      {{/if}}

      {{#each @model.categories as |category|}}
        <section id={{category.id}} class="npn-editors-picks-gallery__category">
          <h2 class="npn-editors-picks-gallery__category-title">
            {{category.label}}
          </h2>
          <div class="npn-editors-picks-gallery__winners">
            {{#each category.winners as |winner index|}}
              <NpnEditorsPicksWinner
                @eager={{if
                  (eq category.id this.firstCategoryId)
                  (eq index 0)
                  false
                }}
                @winner={{winner}}
              />
            {{/each}}
          </div>
        </section>
      {{/each}}

      {{#if @model.recognition}}
        <section
          id="recognition"
          class="npn-editors-picks-gallery__recognition"
        >
          <h2>{{@model.recognition.heading}}</h2>
          <p class="npn-editors-picks-gallery__recognition-name">
            {{#if @model.recognition.username}}
              <a
                href="/u/{{@model.recognition.username}}"
                data-user-card={{@model.recognition.username}}
              >{{@model.recognition.photographer}}</a>
            {{else}}
              {{@model.recognition.photographer}}
            {{/if}}
          </p>
          {{#each @model.recognition.text as |paragraph|}}
            <p>{{paragraph}}</p>
          {{/each}}
          {{#if @model.recognition.images.length}}
            <div class="npn-editors-picks-gallery__recognition-images">
              {{#each @model.recognition.images as |entry|}}
                {{#if entry.image}}
                  <figure>
                    <NpnGalleryImage
                      @alt={{entry.title}}
                      @image={{entry.image}}
                      @maxWidth={{360}}
                      @url={{entry.url}}
                    />
                    <figcaption>{{entry.title}}</figcaption>
                  </figure>
                {{/if}}
              {{/each}}
            </div>
          {{/if}}
          {{#if @model.recognition.username}}
            <a href="/u/{{@model.recognition.username}}/activity/portfolio">
              {{i18n
                "npn_critique_engagement.editors_picks_gallery.portfolio"
                name=@model.recognition.photographer
              }}
            </a>
          {{/if}}
        </section>
      {{/if}}

      <footer class="npn-editors-picks-gallery__footer">
        {{#if @model.topic_url}}
          <a href={{@model.topic_url}} class="btn btn-primary">
            {{dIcon "far-comment"}}
            <span class="d-button-label">
              {{i18n
                "npn_critique_engagement.editors_picks_gallery.congratulate"
              }}
            </span>
          </a>
        {{/if}}
        <a href={{this.weeklyPicksUrl}} class="btn btn-default">
          {{dIcon "star"}}
          <span class="d-button-label">
            {{i18n
              "npn_critique_engagement.editors_picks_gallery.weekly_picks"
            }}
          </span>
        </a>
      </footer>
    </section>
  </template>
}
