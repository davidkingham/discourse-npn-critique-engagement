import { trackedObject } from "@ember/reactive/collections";
import { click, find, focus, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import KeyValueStore from "discourse/lib/key-value-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import NpnReworkPrompt from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-rework-prompt";
import loseConnection from "../helpers/lose-connection";

const TOPIC_ID = 9001;
const VIEWER_ID = 12;
const SHORT = "<p>Nice one.</p>";
const LONG = `<p>${"A considered point about the light. ".repeat(12)}</p>`;

function post(attrs = {}) {
  return trackedObject({
    id: 42,
    post_number: 2,
    post_type: 1,
    user_id: 777,
    username: "alice",
    name: "Alice Example",
    cooked: LONG,
    topic: { archived: false },
    reactions: [],
    current_user_reaction: null,
    likeAction: { canToggle: true },
    ...attrs,
  });
}

function reworkedTopic(posts, attrs = {}) {
  return {
    id: TOPIC_ID,
    npn_critique_rework_prompt: true,
    postStream: { posts },
    ...attrs,
  };
}

module(
  "Integration | Component | NPN Critique Engagement | rework prompt",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      const settings = this.siteSettings;
      settings.npn_critique_rework_prompt_enabled = true;
      settings.npn_critique_award_reactions =
        "award-critique|award-helped-my-work";
      settings.npn_critique_award_menu =
        "award-critique:Valuable critique|award-helped-my-work:Helped my work";
      settings.npn_critique_owner_only_awards = "award-helped-my-work";
      settings.discourse_reactions_enabled_reactions =
        "heart|award-critique|award-helped-my-work";
      settings.discourse_reactions_allow_any_emoji = false;
      this.currentUser.set("id", VIEWER_ID);
      new KeyValueStore("npn_critique_").remove(
        `rework-prompt-dismissed-${TOPIC_ID}`
      );
    });

    test("lists each critic once, in thread order, and never the photographer", async function (assert) {
      const topic = reworkedTopic([
        post({ id: 1, post_number: 1, user_id: VIEWER_ID }),
        post({ id: 2, post_number: 2 }),
        post({ id: 3, post_number: 3, user_id: VIEWER_ID, name: "Me" }),
        post({ id: 4, post_number: 4, user_id: 888, name: "", username: "bo" }),
        post({ id: 5, post_number: 5, cooked: SHORT }),
      ]);

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);

      assert.dom(".npn-rework-prompt").exists();
      assert.dom(".npn-award-chips__award").exists({ count: 2 });
      assert
        .dom("[data-post-id='2'] .npn-award-chips__label")
        .hasText(
          "Alice Example",
          "points at her longer critique, not the short one"
        );
      assert.dom("[data-post-id='4'] .npn-award-chips__label").hasText("bo");
      assert.dom("[data-post-id='5']").doesNotExist();
    });

    test("stays hidden unless the server says to ask", async function (assert) {
      const topic = reworkedTopic([post()], {
        npn_critique_rework_prompt: false,
      });

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);

      assert.dom(".npn-rework-prompt").doesNotExist();
    });

    test("stays hidden when no critic can be awarded", async function (assert) {
      const topic = reworkedTopic([
        post({ current_user_reaction: { id: "heart", can_undo: false } }),
      ]);

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);

      assert.dom(".npn-rework-prompt").doesNotExist();
    });

    test("stays hidden when there is no photographer-only award to give", async function (assert) {
      this.siteSettings.npn_critique_owner_only_awards = "";
      const topic = reworkedTopic([post()]);

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);

      assert.dom(".npn-rework-prompt").doesNotExist();
    });

    test("one tap gives that critic the photographer-only award and keeps the prompt open", async function (assert) {
      const alice = post({ id: 2, post_number: 2 });
      const bo = post({ id: 4, post_number: 4, user_id: 888, name: "Bo" });
      const topic = reworkedTopic([alice, bo]);

      pretender.put(
        "/discourse-reactions/posts/2/custom-reactions/award-helped-my-work/toggle.json",
        () =>
          response({
            reactions: [
              { id: "award-helped-my-work", type: "emoji", count: 1 },
            ],
            current_user_reaction: {
              id: "award-helped-my-work",
              type: "emoji",
              can_undo: true,
            },
            current_user_used_main_reaction: false,
            reaction_users_count: 1,
          })
      );

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);
      const chip = find("[data-post-id='2']");
      await focus(chip);
      await click(chip);

      assert.strictEqual(
        alice.current_user_reaction.id,
        "award-helped-my-work"
      );
      assert.dom(chip).isFocused("the keyboard stays on the button");
      assert.deepEqual(
        this.owner
          .lookup("service:a11y")
          .announcementHistory.map(({ text }) => text),
        [
          i18n("npn_critique_engagement.awards.prompt.given", {
            name: "Alice Example",
          }),
        ],
        "it is read aloud"
      );
      assert.dom("[data-post-id='2']").hasClass("--given");
      assert
        .dom("[data-post-id='4']")
        .doesNotHaveClass("--given", "another critic can still be thanked");
    });

    test("a lost connection is told, and the names can be pressed again", async function (assert) {
      const topic = reworkedTopic([post({ id: 2 })]);
      pretender.put(
        "/discourse-reactions/posts/2/custom-reactions/award-helped-my-work/toggle.json",
        loseConnection
      );
      pretender.get("/posts/2.json", () =>
        response({ reactions: [], current_user_reaction: null })
      );

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);
      await click("[data-post-id='2']");

      assert
        .dom(".npn-rework-prompt [role='alert']")
        .hasText(i18n("npn_critique_engagement.awards.no_answer.not_saved"));
      assert.dom("[data-post-id='2']").doesNotHaveClass("disabled");
    });

    test("'Not now' hides it and keeps it hidden for that topic", async function (assert) {
      const topic = reworkedTopic([post()]);

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);
      await click(".npn-rework-prompt__dismiss");
      assert.dom(".npn-rework-prompt").doesNotExist();

      await render(<template><NpnReworkPrompt @topic={{topic}} /></template>);
      assert.dom(".npn-rework-prompt").doesNotExist();
    });
  }
);
