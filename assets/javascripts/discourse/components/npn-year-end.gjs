import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { userPath } from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import dBoundAvatarTemplate from "discourse/ui-kit/helpers/d-bound-avatar-template";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

function dateLabel(value) {
  return new Date(value).toLocaleDateString(undefined, {
    month: "short",
    day: "numeric",
    year: "numeric",
    timeZone: "UTC",
  });
}

function eq(a, b) {
  return a === b;
}

export default class NpnYearEnd extends Component {
  @service router;

  // The selected category as the server last returned it, keyed to the
  // model it was loaded with so navigating discards it.
  @tracked categoryOverride = null;
  @tracked starredOnly = false;
  @tracked saving = false;

  get category() {
    if (this.categoryOverride?.model === this.args.model) {
      return this.categoryOverride.data;
    }
    return this.args.model.category;
  }

  get categories() {
    const current = this.category;
    return this.args.model.categories.map((cat) => {
      if (!current || cat.key !== current.key) {
        return cat;
      }
      return {
        ...cat,
        submitted: current.submitted,
        top: this.topList.length,
      };
    });
  }

  get topCount() {
    return this.args.model.top_count;
  }

  get topList() {
    return (this.category?.picks ?? [])
      .filter((pick) => pick.rank)
      .sort((a, b) => a.rank - b.rank);
  }

  get topFull() {
    return this.topList.length >= this.topCount;
  }

  get visiblePicks() {
    const picks = this.category?.picks ?? [];
    return this.starredOnly ? picks.filter((pick) => pick.starred) : picks;
  }

  get starredCount() {
    return (this.category?.picks ?? []).filter((pick) => pick.starred).length;
  }

  get canEdit() {
    return this.category?.can_edit;
  }

  get windowLabel() {
    const { start, end } = this.args.model.window;
    return i18n("npn_critique_engagement.year_end.window", {
      start: dateLabel(start),
      end: dateLabel(end),
    });
  }

  setCategory(data) {
    this.categoryOverride = { model: this.args.model, data };
  }

  async save(path, data) {
    this.saving = true;
    try {
      const result = await ajax(`/moderate/year-end/${path}`, {
        type: "PUT",
        data: {
          year: this.args.model.year,
          category: this.category.key,
          ...data,
        },
      });
      this.setCategory(result);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  saveOrder(topicIds) {
    return this.save("order", { topic_ids: topicIds });
  }

  @action
  changeYear(delta) {
    this.router.transitionTo({
      queryParams: { year: this.args.model.year + delta },
    });
  }

  @action
  toggleStarredOnly() {
    this.starredOnly = !this.starredOnly;
  }

  @action
  toggleStar(pick) {
    this.save("entry", {
      topic_id: pick.topic_id,
      state: pick.starred ? "none" : "possible",
    });
  }

  @action
  addToTop(pick) {
    if (this.topFull) {
      return;
    }
    this.saveOrder([...this.topList.map((p) => p.topic_id), pick.topic_id]);
  }

  @action
  removeFromTop(pick) {
    this.saveOrder(
      this.topList.map((p) => p.topic_id).filter((id) => id !== pick.topic_id)
    );
  }

  @action
  move(pick, delta) {
    const ids = this.topList.map((p) => p.topic_id);
    const from = ids.indexOf(pick.topic_id);
    const to = from + delta;
    if (from < 0 || to < 0 || to >= ids.length) {
      return;
    }
    [ids[from], ids[to]] = [ids[to], ids[from]];
    this.saveOrder(ids);
  }

  @action
  saveNote(pick, event) {
    const note = event.target.value;
    if ((pick.note ?? "") === note.trim()) {
      return;
    }
    this.save("entry", { topic_id: pick.topic_id, state: "keep", note });
  }

  @action
  markDone(done) {
    this.save("submit", { done });
  }

  <template>
    <section class="npn-year-end">
      <header class="npn-year-end__header">
        <h1 class="npn-year-end__title">
          {{dIcon "trophy"}}
          {{i18n "npn_critique_engagement.year_end.heading" year=@model.year}}
        </h1>
        <p class="npn-year-end__description">
          {{i18n
            "npn_critique_engagement.year_end.description"
            count=this.topCount
          }}
        </p>
        <div class="npn-year-end__year">
          <DButton
            @action={{fn this.changeYear -1}}
            @icon="chevron-left"
            @ariaLabel="npn_critique_engagement.year_end.previous_year"
            class="btn-default btn-small"
          />
          <span>{{this.windowLabel}}</span>
          <DButton
            @action={{fn this.changeYear 1}}
            @icon="chevron-right"
            @ariaLabel="npn_critique_engagement.year_end.next_year"
            class="btn-default btn-small"
          />
          {{#if @model.is_admin}}
            <LinkTo
              @route="critique-year-end-overview"
              @query={{hash year=@model.year}}
              class="npn-year-end__overview-link"
            >
              {{i18n "npn_critique_engagement.year_end.overview_link"}}
              {{dIcon "chevron-right"}}
            </LinkTo>
          {{/if}}
        </div>
      </header>

      <nav class="npn-year-end__categories">
        {{#each this.categories as |cat|}}
          <LinkTo
            @route="critique-year-end"
            @query={{hash year=@model.year category=cat.key}}
            class="npn-year-end__category
              {{if (eq cat.key this.category.key) '--active'}}
              {{if cat.can_edit '--yours'}}"
          >
            <span class="npn-year-end__category-label">{{cat.label}}</span>
            <span class="npn-year-end__category-meta">
              {{i18n
                "npn_critique_engagement.year_end.category_meta"
                picks=cat.picks
                top=cat.top
                max=this.topCount
              }}
              {{#if cat.submitted}}
                {{dIcon "check"}}
              {{/if}}
            </span>
          </LinkTo>
        {{/each}}
      </nav>

      {{#if this.category}}
        <section class="npn-year-end__top">
          <div class="npn-year-end__top-header">
            <h2>
              {{i18n
                "npn_critique_engagement.year_end.top_title"
                category=this.category.label
                count=this.topCount
              }}
            </h2>
            {{#if this.canEdit}}
              {{#if this.category.submitted}}
                <span class="npn-year-end__done">
                  {{dIcon "check"}}
                  {{i18n "npn_critique_engagement.year_end.done_mine"}}
                </span>
                <DButton
                  @action={{fn this.markDone false}}
                  @label="npn_critique_engagement.year_end.reopen"
                  @disabled={{this.saving}}
                  class="btn-flat btn-small"
                />
              {{else}}
                <DButton
                  @action={{fn this.markDone true}}
                  @icon="check"
                  @label="npn_critique_engagement.year_end.mark_done"
                  @disabled={{this.saving}}
                  class="btn-primary btn-small"
                />
              {{/if}}
            {{else}}
              <span class="npn-year-end__read-only">
                {{i18n "npn_critique_engagement.year_end.read_only"}}
              </span>
            {{/if}}
          </div>

          {{#if this.topList.length}}
            <ol class="npn-year-end__top-list">
              {{#each this.topList as |pick index|}}
                <li class="npn-year-end__top-row">
                  <span class="npn-year-end__rank">{{pick.rank}}</span>
                  <a href={{pick.url}} class="npn-year-end__top-thumb">
                    {{#if pick.image_url}}
                      <img src={{pick.image_url}} alt="" loading="lazy" />
                    {{/if}}
                  </a>
                  <div class="npn-year-end__top-body">
                    <a href={{pick.url}} class="npn-year-end__topic">
                      {{pick.title}}
                    </a>
                    <span class="npn-year-end__by">@{{pick.username}}</span>
                    {{#if pick.challenge_title}}
                      <span class="npn-year-end__theme">
                        {{i18n
                          "npn_critique_engagement.year_end.challenge_theme"
                          title=pick.challenge_title
                        }}
                      </span>
                    {{/if}}
                    {{#if this.canEdit}}
                      <textarea
                        class="npn-year-end__note"
                        placeholder={{i18n
                          "npn_critique_engagement.year_end.note_placeholder"
                        }}
                        maxlength="500"
                        {{on "change" (fn this.saveNote pick)}}
                      >{{pick.note}}</textarea>
                    {{else if pick.note}}
                      <p class="npn-year-end__note-text">{{pick.note}}</p>
                    {{/if}}
                  </div>
                  {{#if this.canEdit}}
                    <div class="npn-year-end__top-actions">
                      <DButton
                        @action={{fn this.move pick -1}}
                        @icon="chevron-up"
                        @disabled={{eq index 0}}
                        @ariaLabel="npn_critique_engagement.year_end.move_up"
                        class="btn-flat btn-small"
                      />
                      <DButton
                        @action={{fn this.move pick 1}}
                        @icon="chevron-down"
                        @ariaLabel="npn_critique_engagement.year_end.move_down"
                        class="btn-flat btn-small"
                      />
                      <DButton
                        @action={{fn this.removeFromTop pick}}
                        @icon="xmark"
                        @ariaLabel="npn_critique_engagement.year_end.remove_from_top"
                        class="btn-flat btn-small"
                      />
                    </div>
                  {{/if}}
                </li>
              {{/each}}
            </ol>
          {{else}}
            <p class="npn-year-end__empty">
              {{i18n "npn_critique_engagement.year_end.top_empty"}}
            </p>
          {{/if}}
        </section>

        <section class="npn-year-end__picks">
          <div class="npn-year-end__picks-header">
            <h2>
              {{i18n
                "npn_critique_engagement.year_end.picks_title"
                count=this.category.picks.length
              }}
            </h2>
            <DButton
              @action={{this.toggleStarredOnly}}
              @icon="star"
              @translatedLabel={{if
                this.starredOnly
                (i18n "npn_critique_engagement.year_end.show_all")
                (i18n
                  "npn_critique_engagement.year_end.show_starred"
                  count=this.starredCount
                )
              }}
              class="btn-default btn-small"
            />
          </div>

          {{#if this.visiblePicks.length}}
            <ul class="npn-year-end__grid">
              {{#each this.visiblePicks as |pick|}}
                <li
                  class="npn-year-end__card
                    {{if pick.starred '--starred'}}
                    {{if pick.rank '--ranked'}}"
                >
                  <a class="npn-year-end__image-link" href={{pick.url}}>
                    {{#if pick.image_url}}
                      <img
                        class="npn-year-end__image"
                        src={{pick.image_url}}
                        alt=""
                        loading="lazy"
                      />
                    {{else}}
                      <div class="npn-year-end__image --placeholder">
                        {{dIcon "image"}}
                      </div>
                    {{/if}}
                    {{#if pick.rank}}
                      <span class="npn-year-end__badge">#{{pick.rank}}</span>
                    {{/if}}
                    {{#if pick.starred}}
                      <span class="npn-year-end__star-flag">
                        {{dIcon "star"}}
                      </span>
                    {{/if}}
                    {{#if pick.revised}}
                      <span class="npn-year-end__revised">
                        {{i18n "npn_critique_engagement.year_end.revised"}}
                      </span>
                    {{/if}}
                  </a>
                  <div class="npn-year-end__body">
                    <a class="npn-year-end__topic" href={{pick.url}}>
                      {{pick.title}}
                    </a>
                    {{#if pick.challenge_title}}
                      <span class="npn-year-end__theme">
                        {{i18n
                          "npn_critique_engagement.year_end.challenge_theme"
                          title=pick.challenge_title
                        }}
                      </span>
                    {{/if}}
                    <a
                      class="npn-year-end__member"
                      href={{userPath pick.username}}
                      data-user-card={{pick.username}}
                    >
                      {{dBoundAvatarTemplate pick.avatar_template "small"}}
                      <span>{{pick.username}}</span>
                    </a>
                    <div class="npn-year-end__meta">
                      {{dFormatDate pick.created_at format="tiny"}}
                      {{#if pick.picked_by}}
                        ·
                        {{i18n
                          "npn_critique_engagement.year_end.picked_by"
                          username=pick.picked_by
                        }}
                      {{/if}}
                    </div>
                    {{#if pick.activity}}
                      <div class="npn-year-end__activity">
                        {{i18n
                          "npn_critique_engagement.year_end.activity"
                          picks=pick.activity.picks
                          critiques=pick.activity.critiques
                        }}
                      </div>
                    {{/if}}
                    {{#if this.canEdit}}
                      <div class="npn-year-end__actions">
                        <DButton
                          @action={{fn this.toggleStar pick}}
                          @icon="star"
                          @label={{if
                            pick.starred
                            "npn_critique_engagement.year_end.unstar"
                            "npn_critique_engagement.year_end.star"
                          }}
                          @disabled={{this.saving}}
                          class={{if
                            pick.starred
                            "npn-year-end__star btn-small --on"
                            "npn-year-end__star btn-default btn-small"
                          }}
                        />
                        {{#unless pick.rank}}
                          <DButton
                            @action={{fn this.addToTop pick}}
                            @icon="trophy"
                            @label="npn_critique_engagement.year_end.add_to_top"
                            @disabled={{if this.saving true this.topFull}}
                            class="btn-primary btn-small"
                          />
                        {{/unless}}
                      </div>
                    {{/if}}
                  </div>
                </li>
              {{/each}}
            </ul>
          {{else}}
            <p class="npn-year-end__empty">
              {{i18n "npn_critique_engagement.year_end.no_picks"}}
            </p>
          {{/if}}
        </section>
      {{else}}
        <p class="npn-year-end__choose">
          {{i18n "npn_critique_engagement.year_end.choose_category"}}
        </p>
      {{/if}}
    </section>
  </template>
}
