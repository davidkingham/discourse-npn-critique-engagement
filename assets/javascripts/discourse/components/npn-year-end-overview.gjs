import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { array, concat, fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import NpnYearEndGalleryForm from "./npn-year-end-gallery-form";

const PLACES = [1, 2, 3];
const GUIDE_STEPS = [
  "tags",
  "lists",
  "places",
  "recognition",
  "topic",
  "publish",
  "after",
];
const GUIDE_RULES = ["one_award", "moderators", "activity", "creative"];

function placeLabel(place) {
  return i18n(`npn_critique_engagement.year_end.places.${place}`);
}

function eq(a, b) {
  return a === b;
}

function stringValue(value) {
  return value ? String(value) : "";
}

export default class NpnYearEndOverview extends Component {
  @service composer;

  // Place changes applied locally, keyed to the model they were made on.
  @tracked placesOverride = null;
  @tracked building = false;

  // Open until this year is published, so it's there when the work starts.
  get guideOpen() {
    return !this.args.model.gallery?.published_at;
  }

  get nextYear() {
    return this.args.model.year + 1;
  }

  get places() {
    if (this.placesOverride?.model === this.args.model) {
      return this.placesOverride.places;
    }
    return {};
  }

  get categories() {
    const labels = Object.fromEntries(
      this.args.model.categories.map((cat) => [cat.key, cat.label])
    );
    const placeFor = (category, topicId, fallback) => {
      const key = `${category}:${topicId}`;
      return key in this.places ? this.places[key] : fallback;
    };

    return this.args.model.categories.map((cat) => ({
      ...cat,
      entries: cat.entries.map((entry) => {
        const also = entry.also_in.map((other) => ({
          ...other,
          label: labels[other.category] ?? other.category,
          place: placeFor(other.category, other.topic_id, other.place),
        }));
        return {
          ...entry,
          place: placeFor(cat.key, entry.topic_id, entry.place),
          also_in: also,
          placedElsewhere: also.some((other) => other.place),
        };
      }),
    }));
  }

  get placedCount() {
    return this.categories.reduce(
      (sum, cat) => sum + cat.entries.filter((entry) => entry.place).length,
      0
    );
  }

  @action
  async setPlace(category, entry, event) {
    const value = event.target.value;
    const place = value ? parseInt(value, 10) : null;
    try {
      await ajax("/moderate/year-end/place", {
        type: "PUT",
        data: {
          year: this.args.model.year,
          category,
          topic_id: entry.topic_id,
          place: place ?? "",
        },
      });

      const places = { ...this.places };
      // One entry per place in a category: clear whoever held it before.
      if (place) {
        const cat = this.categories.find((c) => c.key === category);
        cat.entries.forEach((other) => {
          if (other.topic_id !== entry.topic_id && other.place === place) {
            places[`${category}:${other.topic_id}`] = null;
          }
        });
      }
      places[`${category}:${entry.topic_id}`] = place;
      this.placesOverride = { model: this.args.model, places };
    } catch (error) {
      // Put the menu back to the place the server still has.
      event.target.value = entry.place ? String(entry.place) : "";
      popupAjaxError(error);
    }
  }

  @action
  async buildTopic() {
    this.building = true;
    try {
      const result = await ajax("/moderate/year-end/winners.json", {
        data: { year: this.args.model.year },
      });
      this.composer.openNewTopic({ title: result.title, body: result.raw });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.building = false;
    }
  }

  <template>
    <section class="npn-year-end npn-year-end-overview">
      <header class="npn-year-end__header">
        <h1 class="npn-year-end__title">
          {{dIcon "trophy"}}
          {{i18n
            "npn_critique_engagement.year_end.overview_heading"
            year=@model.year
          }}
        </h1>
        <p class="npn-year-end__description">
          {{i18n "npn_critique_engagement.year_end.overview_description"}}
        </p>
        <details class="npn-year-end-overview__guide" open={{this.guideOpen}}>
          <summary>{{i18n
              "npn_critique_engagement.year_end.guide.title"
            }}</summary>
          <h3>{{i18n "npn_critique_engagement.year_end.guide.steps_title"}}</h3>
          <ol>
            {{#each GUIDE_STEPS as |step|}}
              <li>{{i18n
                  (concat "npn_critique_engagement.year_end.guide.steps." step)
                  year=@model.year
                  next_year=this.nextYear
                }}</li>
            {{/each}}
          </ol>
          <h3>{{i18n "npn_critique_engagement.year_end.guide.rules_title"}}</h3>
          <ul>
            {{#each GUIDE_RULES as |rule|}}
              <li>{{i18n
                  (concat "npn_critique_engagement.year_end.guide.rules." rule)
                }}</li>
            {{/each}}
          </ul>
        </details>
        <div class="npn-year-end__year">
          <LinkTo
            @route="critique-year-end"
            @query={{hash year=@model.year category=null}}
          >
            {{dIcon "chevron-left"}}
            {{i18n "npn_critique_engagement.year_end.back_to_lists"}}
          </LinkTo>
          <DButton
            @action={{this.buildTopic}}
            @icon="pen"
            @label="npn_critique_engagement.year_end.build_topic"
            @title="npn_critique_engagement.year_end.build_topic_title"
            @disabled={{if this.building true (eq this.placedCount 0)}}
            class="btn-default"
          />
        </div>
      </header>

      {{#if @model.gallery}}
        {{#each (array @model) key="year" as |model|}}
          <NpnYearEndGalleryForm
            @gallery={{model.gallery}}
            @placedCount={{this.placedCount}}
            @year={{model.year}}
          />
        {{/each}}
      {{/if}}

      {{#each this.categories as |cat|}}
        <section class="npn-year-end-overview__category">
          <h2>{{cat.label}}</h2>
          <p class="npn-year-end-overview__mods">
            {{#if cat.moderators.length}}
              {{#each cat.moderators as |mod|}}
                <span
                  class="npn-year-end-overview__mod
                    {{if mod.submitted_at '--done'}}"
                >
                  @{{mod.username}}
                  {{#if mod.submitted_at}}
                    {{dIcon "check"}}
                  {{else}}
                    ({{i18n "npn_critique_engagement.year_end.in_progress"}})
                  {{/if}}
                </span>
              {{/each}}
            {{else}}
              {{i18n "npn_critique_engagement.year_end.no_lists"}}
            {{/if}}
          </p>

          {{#if cat.entries.length}}
            <ol class="npn-year-end__top-list">
              {{#each cat.entries as |entry|}}
                <li
                  class="npn-year-end__top-row
                    {{if entry.placedElsewhere '--conflict'}}"
                >
                  <span
                    class="npn-year-end__rank"
                    title={{i18n
                      "npn_critique_engagement.year_end.votes_title"
                      count=entry.votes.length
                    }}
                  >{{entry.votes.length}}</span>
                  <a href={{entry.url}} class="npn-year-end__top-thumb">
                    {{#if entry.image_url}}
                      <img src={{entry.image_url}} alt="" loading="lazy" />
                    {{/if}}
                  </a>
                  <div class="npn-year-end__top-body">
                    <a href={{entry.url}} class="npn-year-end__topic">
                      {{entry.title}}
                    </a>
                    <span class="npn-year-end__by">@{{entry.username}}</span>
                    {{#if entry.challenge_title}}
                      <span class="npn-year-end__theme">
                        {{i18n
                          "npn_critique_engagement.year_end.challenge_theme"
                          title=entry.challenge_title
                        }}
                      </span>
                    {{/if}}
                    {{#if entry.activity}}
                      <span class="npn-year-end__activity">
                        {{i18n
                          "npn_critique_engagement.year_end.activity"
                          picks=entry.activity.picks
                          critiques=entry.activity.critiques
                        }}
                      </span>
                    {{/if}}
                    {{#each entry.votes as |vote|}}
                      <span class="npn-year-end-overview__vote">
                        @{{vote.username}}
                        #{{vote.rank}}{{#if vote.note}}:
                          <em>{{vote.note}}</em>{{/if}}
                      </span>
                    {{/each}}
                    {{#each entry.also_in as |other|}}
                      <span
                        class="npn-year-end__also {{if other.place '--placed'}}"
                      >
                        {{dIcon "triangle-exclamation"}}
                        {{#if other.place}}
                          {{i18n
                            "npn_critique_engagement.year_end.also_placed"
                            category=other.label
                            place=(placeLabel other.place)
                          }}
                        {{else}}
                          {{i18n
                            "npn_critique_engagement.year_end.also_listed"
                            category=other.label
                          }}
                        {{/if}}
                      </span>
                    {{/each}}
                  </div>
                  <select
                    class="npn-year-end__place"
                    aria-label={{i18n
                      "npn_critique_engagement.year_end.place_label"
                    }}
                    {{on "change" (fn this.setPlace cat.key entry)}}
                  >
                    <option value="" selected={{unless entry.place true}}>
                      {{i18n "npn_critique_engagement.year_end.no_place"}}
                    </option>
                    {{#each PLACES as |place|}}
                      <option
                        value={{place}}
                        selected={{eq
                          (stringValue entry.place)
                          (stringValue place)
                        }}
                      >
                        {{placeLabel place}}
                      </option>
                    {{/each}}
                  </select>
                </li>
              {{/each}}
            </ol>
          {{else}}
            <p class="npn-year-end__empty">
              {{i18n "npn_critique_engagement.year_end.top_empty"}}
            </p>
          {{/if}}
        </section>
      {{/each}}
    </section>
  </template>
}
