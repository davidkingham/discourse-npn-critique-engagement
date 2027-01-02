import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat, fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { trackedSet } from "@ember/reactive/collections";
import { cancel } from "@ember/runloop";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import discourseLater from "discourse/lib/later";
import { eq } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const PREFIX = "npn_critique_engagement.admin.close_account";
const ASK_AGAIN_MS = 2000;
// From here on a run takes long enough to pick a quiet hour for it.
const MANY_POSTS = 1000;

// The lines under "What goes", in this order, each with its count.
const GOING = [
  "threads",
  "replies",
  "messages",
  "conversations",
  "automatic_messages",
  "photographs",
  "likes_given",
];

const Places = <template>
  <ul class="npn-close-account__places">
    {{#each @places key="key" as |place|}}
      <li class="npn-close-account__place">
        <label class="checkbox-label">
          <input
            checked={{@chosen.has place.key}}
            type="checkbox"
            {{on "change" (fn @onToggle place.key)}}
          />
          <span>{{i18n (concat PREFIX ".places." place.kind)}}</span>
        </label>
        {{#if place.mixed}}
          <p class="npn-close-account__warning">
            {{i18n "npn_critique_engagement.admin.close_account.mixed"}}
            <a href={{@url}} rel="noopener noreferrer" target="_blank">{{i18n
                "npn_critique_engagement.admin.close_account.open_post"
              }}</a>
          </p>
        {{/if}}
        {{#if place.text}}
          <pre class="npn-close-account__text">{{place.text}}</pre>
        {{/if}}
        {{#each place.images as |image|}}
          <img
            class="npn-close-account__image"
            alt=""
            loading="lazy"
            src={{image}}
          />
        {{/each}}
      </li>
    {{/each}}
  </ul>
</template>;

const Links = <template>
  <details class="npn-close-account__conversations">
    <summary>{{i18n (concat PREFIX "." @label)}}</summary>
    <ul>
      {{#each @items as |item|}}
        <li>
          <a
            href={{item.url}}
            rel="noopener noreferrer"
            target="_blank"
          >{{item.title}}</a>
          {{yield item}}
        </li>
      {{/each}}
    </ul>
  </details>
</template>;

const Conversations = <template>
  <Links @items={{@conversations}} @label={{@label}} as |conversation|>
    {{i18n
      "npn_critique_engagement.admin.close_account.messages_by_others"
      count=conversation.others_messages
    }}
  </Links>
</template>;

const Videos = <template>
  <ul>
    {{#each @videos as |video|}}
      <li>
        <a
          href={{video.url}}
          rel="noopener noreferrer"
          target="_blank"
        >{{video.url}}</a>
      </li>
    {{/each}}
  </ul>
</template>;

// Shows what closing a member's account would do, lets an administrator tick
// what should go from other members' posts, and starts it once they have typed
// the member's username. Then it follows the run.
export default class NpnCloseAccount extends Component {
  @tracked loading = false;
  // {closure, preview} as the server last returned them, newer than the model.
  @tracked latest = null;

  chosen = trackedSet();
  formData = { username: "" };

  #timer;

  constructor() {
    super(...arguments);
    this.#follow();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#timer);
  }

  get closure() {
    return (this.latest ?? this.args.model).closure;
  }

  get preview() {
    return (this.latest ?? this.args.model).preview;
  }

  get url() {
    return `/admin/plugins/critique-engagement/close-account/${this.args.model.userId}`;
  }

  get user() {
    return this.args.model.user;
  }

  get title() {
    return this.isDone
      ? i18n(`${PREFIX}.title_closed`)
      : i18n(`${PREFIX}.title`, { username: this.user?.username ?? "" });
  }

  get description() {
    return this.isDone || this.isRunning ? null : i18n(`${PREFIX}.description`);
  }

  get refusal() {
    const { refusal } = this.args.model;
    return refusal && i18n(`${PREFIX}.reasons.${refusal}`);
  }

  get isRunning() {
    return ["waiting", "running"].includes(this.closure?.state);
  }

  get isDone() {
    return ["files", "closed"].includes(this.closure?.state);
  }

  get stopped() {
    if (this.closure?.state === "stopped") {
      return i18n(`${PREFIX}.reasons.${this.closure.reason}`);
    }
  }

  get isDeletingFiles() {
    return this.closure?.state === "files";
  }

  get filesFailed() {
    return this.isDeletingFiles ? (this.closure.result.files_failed ?? 0) : 0;
  }

  get progress() {
    const { done, total } = this.closure.progress ?? {};
    return total ? { done, total } : null;
  }

  get going() {
    const { counts } = this.preview;
    return GOING.filter((key) => counts[key] > 0).map((key) => {
      const text = i18n(`${PREFIX}.going.${key}`, { count: counts[key] });
      const others =
        key === "conversations" && counts.conversation_messages > 0
          ? i18n(`${PREFIX}.going.conversation_messages`, {
              count: counts.conversation_messages,
            })
          : "";
      return `${text} ${others}`.trim();
    });
  }

  get staying() {
    const { counts } = this.preview;
    return [
      counts.critiques > 0 &&
        i18n(`${PREFIX}.staying.critiques`, { count: counts.critiques }),
      this.preview.doubtful_conversations.length > 0 &&
        i18n(`${PREFIX}.staying.doubtful_conversations`, {
          count: this.preview.doubtful_conversations.length,
        }),
      i18n(`${PREFIX}.staying.others`),
      this.preview.mentions > 0 &&
        i18n(`${PREFIX}.staying.mentions`, { count: this.preview.mentions }),
    ].filter(Boolean);
  }

  get videosOfTheirs() {
    return this.preview.videos.filter((video) => video.certain);
  }

  // Somebody has to look at these before they delete one.
  get unsureVideos() {
    return this.preview.videos.filter((video) => !video.certain);
  }

  get byHand() {
    const {
      archive_years: years,
      days_in_bin: days,
      web_hooks: webHooks,
    } = this.preview;
    return [
      years.length &&
        i18n(`${PREFIX}.by_hand.archive`, { years: years.join(", ") }),
      webHooks > 0 && i18n(`${PREFIX}.by_hand.web_hooks`, { count: webHooks }),
      i18n(`${PREFIX}.by_hand.elsewhere`),
      i18n(`${PREFIX}.by_hand.later`, { days }),
    ].filter(Boolean);
  }

  get takesLong() {
    const { threads, replies, messages } = this.preview.counts;
    return threads + replies + messages >= MANY_POSTS;
  }

  // Without the pictures that somebody else uploaded, and without the places that
  // may have something of somebody else's in them. Only a person can tell, so each
  // needs a look and a tick.
  get keysOfTheirs() {
    return this.preview.others_posts.flatMap((post) =>
      post.places
        .filter((place) => place.kind !== "other_picture" && !place.mixed)
        .map((place) => place.key)
    );
  }

  get chosenLabel() {
    return i18n(`${PREFIX}.chosen`, { count: this.chosen.size });
  }

  get result() {
    const { result } = this.closure;
    return [
      "threads",
      "replies",
      "messages",
      "conversations",
      "files_deleted",
      "files_kept",
      "compared_posts",
      "changed_meanwhile",
      "late_posts",
    ]
      .filter((key) => result[key] > 0)
      .map((key) => i18n(`${PREFIX}.result.${key}`, { count: result[key] }));
  }

  @action
  toggle(key, event) {
    event.target.checked ? this.chosen.add(key) : this.chosen.delete(key);
  }

  @action
  tickTheirs() {
    this.keysOfTheirs.forEach((key) => this.chosen.add(key));
  }

  @action
  untickAll() {
    this.chosen.clear();
  }

  @action
  checkName(name, value, { addError }) {
    const typed = value?.trim().replace(/^@/, "").normalize().toLowerCase();
    if (typed !== this.user.username.normalize().toLowerCase()) {
      addError(name, {
        title: i18n(`${PREFIX}.username_label`),
        message: i18n(`${PREFIX}.wrong_name`, { username: this.user.username }),
      });
    }
  }

  @action
  async close({ username }) {
    try {
      const { closure } = await ajax(this.url, {
        type: "POST",
        data: {
          username,
          digest: this.preview.digest,
          chosen: [...this.chosen].join(","),
        },
      });
      this.latest = { closure };
      this.#follow();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async lookAgain() {
    this.loading = true;
    try {
      const { closure, preview } = await ajax(this.url);
      this.chosen.clear();
      this.latest = { closure, preview };
      this.#follow();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  @action
  async retryFiles() {
    this.loading = true;
    try {
      await ajax(`${this.url}/files`, { type: "POST" });
      this.#follow();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  // Asks how far it is until it's done or stopped. A question that fails is
  // simply asked again, because the run goes on without this page.
  #follow() {
    cancel(this.#timer);
    if (!this.isRunning && !this.isDeletingFiles) {
      return;
    }
    this.#timer = discourseLater(async () => {
      try {
        const { closure } = await ajax(`${this.url}/status`);
        if (this.isDestroying) {
          return;
        }
        // After a stop there is no preview either: what was ticked belongs to a
        // page that may be out of date.
        this.latest = { closure };
      } catch {
        // Asked again below.
      }
      if (!this.isDestroying && !this.filesFailed) {
        this.#follow();
      }
    }, ASK_AGAIN_MS);
  }

  <template>
    <div class="npn-close-account">
      {{#if this.user}}
        {{#unless this.isDone}}
          <a
            class="btn btn-transparent back-button"
            href={{getURL
              (concat "/admin/users/" this.user.id "/" this.user.username)
            }}
          >
            {{dIcon "chevron-left"}}
            {{i18n "npn_critique_engagement.admin.close_account.back"}}
          </a>
        {{/unless}}
      {{/if}}

      <DPageSubheader
        @descriptionLabel={{this.description}}
        @titleLabel={{this.title}}
      />

      {{#if this.refusal}}
        <p class="alert alert-error npn-close-account__refusal">
          {{this.refusal}}
        </p>
      {{else if this.isRunning}}
        <div class="npn-close-account__running" aria-live="polite">
          <p>{{i18n "npn_critique_engagement.admin.close_account.running"}}</p>
          {{#if this.progress}}
            <progress
              class="npn-close-account__progress"
              aria-label={{i18n
                "npn_critique_engagement.admin.close_account.progress_label"
              }}
              max={{this.progress.total}}
              value={{this.progress.done}}
            ></progress>
            <p>
              {{i18n
                "npn_critique_engagement.admin.close_account.progress"
                done=this.progress.done
                total=this.progress.total
              }}
            </p>
          {{/if}}
        </div>
      {{else if this.isDone}}
        <div class="npn-close-account__done">
          <p class="alert alert-success">
            {{i18n "npn_critique_engagement.admin.close_account.done"}}
          </p>
          <p>
            {{i18n
              "npn_critique_engagement.admin.close_account.done_by"
              username=this.closure.closed_by
            }}
            {{dFormatDate this.closure.closed_at leaveAgo="true"}}
          </p>
          <ul class="npn-close-account__list">
            {{#each this.result as |line|}}
              <li>{{line}}</li>
            {{/each}}
          </ul>
          {{#if this.filesFailed}}
            <div class="alert alert-error">
              <p>
                {{i18n
                  "npn_critique_engagement.admin.close_account.files_failed"
                  count=this.filesFailed
                }}
              </p>
              <DButton
                class="btn-default npn-close-account__retry"
                @action={{this.retryFiles}}
                @isLoading={{this.loading}}
                @label="npn_critique_engagement.admin.close_account.retry_files"
              />
            </div>
          {{else if this.isDeletingFiles}}
            <p>
              {{i18n "npn_critique_engagement.admin.close_account.files"}}
            </p>
          {{/if}}
        </div>
      {{else}}
        {{#if this.stopped}}
          <div class="alert alert-error npn-close-account__stopped">
            <p>
              <strong>
                {{i18n
                  "npn_critique_engagement.admin.close_account.nothing_changed"
                }}
              </strong>
              {{this.stopped}}
            </p>
            {{#unless this.preview}}
              <DButton
                class="btn-default npn-close-account__look-again"
                @action={{this.lookAgain}}
                @isLoading={{this.loading}}
                @label="npn_critique_engagement.admin.close_account.look_again"
              />
            {{/unless}}
          </div>
        {{/if}}

        {{#if this.preview}}
          <AdminConfigAreaCard
            @heading="npn_critique_engagement.admin.close_account.going_title"
          >
            <:content>
              <ul class="npn-close-account__list npn-close-account__going">
                {{#each this.going as |line|}}
                  <li>{{line}}</li>
                {{/each}}
                <li>
                  {{i18n
                    "npn_critique_engagement.admin.close_account.going.account"
                  }}
                </li>
              </ul>
              {{#if this.preview.conversations.length}}
                <Conversations
                  @conversations={{this.preview.conversations}}
                  @label="show_conversations"
                />
              {{/if}}
              {{#if this.preview.shared_posts.length}}
                <p class="npn-close-account__shared">
                  {{i18n
                    "npn_critique_engagement.admin.close_account.shared_posts"
                    count=this.preview.shared_posts.length
                  }}
                </p>
                <Links
                  @items={{this.preview.shared_posts}}
                  @label="show_shared_posts"
                />
              {{/if}}
            </:content>
          </AdminConfigAreaCard>

          <AdminConfigAreaCard
            @heading="npn_critique_engagement.admin.close_account.staying_title"
          >
            <:content>
              <ul class="npn-close-account__list npn-close-account__staying">
                {{#each this.staying as |line|}}
                  <li>{{line}}</li>
                {{/each}}
              </ul>
              {{#if this.preview.doubtful_conversations.length}}
                <Conversations
                  @conversations={{this.preview.doubtful_conversations}}
                  @label="show_doubtful_conversations"
                />
              {{/if}}
            </:content>
          </AdminConfigAreaCard>

          <AdminConfigAreaCard
            @heading="npn_critique_engagement.admin.close_account.others_title"
          >
            <:content>
              {{#if this.preview.others_posts.length}}
                <p>
                  {{i18n
                    "npn_critique_engagement.admin.close_account.others_description"
                  }}
                </p>
                <div class="npn-close-account__tick-actions">
                  <DButton
                    class="btn-default btn-small npn-close-account__tick-all"
                    @action={{this.tickTheirs}}
                    @disabled={{eq this.keysOfTheirs.length 0}}
                    @label="npn_critique_engagement.admin.close_account.tick_all"
                  />
                  <DButton
                    class="btn-default btn-small"
                    @action={{this.untickAll}}
                    @label="npn_critique_engagement.admin.close_account.untick_all"
                  />
                  <span aria-live="polite">{{this.chosenLabel}}</span>
                </div>
                <ul class="npn-close-account__posts">
                  {{#each this.preview.others_posts key="id" as |post|}}
                    <li class="npn-close-account__post">
                      <p class="npn-close-account__post-title">
                        <a
                          href={{post.url}}
                          rel="noopener noreferrer"
                          target="_blank"
                        >
                          {{#if post.username}}
                            {{i18n
                              "npn_critique_engagement.admin.close_account.post"
                              username=post.username
                              title=post.title
                            }}
                          {{else}}
                            {{i18n
                              "npn_critique_engagement.admin.close_account.post_somebody"
                              title=post.title
                            }}
                          {{/if}}
                        </a>
                        {{#if post.deleted}}
                          <span class="npn-close-account__note">
                            {{i18n
                              "npn_critique_engagement.admin.close_account.post_deleted"
                            }}
                          </span>
                        {{/if}}
                        {{#if post.private}}
                          <span class="npn-close-account__note">
                            {{i18n
                              "npn_critique_engagement.admin.close_account.post_private"
                            }}
                          </span>
                        {{/if}}
                      </p>
                      {{#if post.by_hand}}
                        <p class="npn-close-account__warning">
                          {{i18n
                            "npn_critique_engagement.admin.close_account.post_by_hand"
                          }}
                        </p>
                      {{/if}}
                      <Places
                        @chosen={{this.chosen}}
                        @onToggle={{this.toggle}}
                        @places={{post.places}}
                        @url={{post.url}}
                      />
                    </li>
                  {{/each}}
                </ul>
              {{else}}
                <p>
                  {{i18n
                    "npn_critique_engagement.admin.close_account.others_none"
                  }}
                </p>
              {{/if}}
            </:content>
          </AdminConfigAreaCard>

          <AdminConfigAreaCard
            @heading="npn_critique_engagement.admin.close_account.by_hand_title"
          >
            <:content>
              <ul class="npn-close-account__list npn-close-account__by-hand">
                <li>
                  {{i18n
                    "npn_critique_engagement.admin.close_account.by_hand.email"
                  }}
                  {{#each this.preview.emails as |email|}}
                    <strong class="npn-close-account__email">{{email}}</strong>
                  {{/each}}
                </li>
                {{#if this.videosOfTheirs.length}}
                  <li class="npn-close-account__videos">
                    {{i18n
                      "npn_critique_engagement.admin.close_account.by_hand.videos"
                    }}
                    <Videos @videos={{this.videosOfTheirs}} />
                  </li>
                {{/if}}
                {{#if this.unsureVideos.length}}
                  <li class="npn-close-account__unsure-videos">
                    <span class="npn-close-account__warning">
                      {{i18n
                        "npn_critique_engagement.admin.close_account.by_hand.unsure_videos"
                      }}
                    </span>
                    <Videos @videos={{this.unsureVideos}} />
                  </li>
                {{/if}}
                {{#each this.byHand as |line|}}
                  <li>{{line}}</li>
                {{/each}}
              </ul>
            </:content>
          </AdminConfigAreaCard>

          <AdminConfigAreaCard
            class="npn-close-account__confirm"
            @heading="npn_critique_engagement.admin.close_account.confirm_title"
          >
            <:content>
              <p>
                {{i18n
                  "npn_critique_engagement.admin.close_account.confirm_description"
                }}
              </p>
              {{#if this.takesLong}}
                <p class="npn-close-account__warning">
                  {{i18n
                    "npn_critique_engagement.admin.close_account.takes_long"
                  }}
                </p>
              {{/if}}
              <Form @data={{this.formData}} @onSubmit={{this.close}} as |form|>
                <form.Field
                  @format="large"
                  @name="username"
                  @title={{i18n
                    "npn_critique_engagement.admin.close_account.username_label"
                  }}
                  @type="input"
                  @validate={{this.checkName}}
                  @validation="required"
                  as |field|
                >
                  <field.Control autocomplete="off" spellcheck="false" />
                </form.Field>
                <form.Actions>
                  <form.Submit
                    class="btn-danger npn-close-account__submit"
                    @label="npn_critique_engagement.admin.close_account.submit"
                  />
                </form.Actions>
              </Form>
            </:content>
          </AdminConfigAreaCard>
        {{/if}}
      {{/if}}
    </div>
  </template>
}
