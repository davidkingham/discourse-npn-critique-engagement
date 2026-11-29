import { trackedObject } from "@ember/reactive/collections";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import NpnAwardPrompt from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-award-prompt";

const CRITIQUE_CATEGORY_ID = 87;
const VIEWER_ID = 12;
const OTHER_MEMBER_ID = 777;

// A critique of the viewer's own photo: someone else's reply, in the
// critique category, on a topic the viewer started. Tracked, because the
// prompt has to re-render when the toggle endpoint's answer is copied back
// onto the post, as the real post model does.
function critiqueOfMyPhoto(attrs = {}) {
  return trackedObject({
    id: 42,
    post_number: 3,
    yours: false,
    username: "alice",
    name: "Alice Example",
    topic: {
      archived: false,
      user_id: VIEWER_ID,
      category_id: CRITIQUE_CATEGORY_ID,
    },
    reactions: [],
    current_user_reaction: null,
    likeAction: { canToggle: true },
    ...attrs,
  });
}

module(
  "Integration | Component | NPN Critique Engagement | award prompt",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      const settings = this.siteSettings;
      settings.npn_critique_engagement_enabled = true;
      settings.npn_critique_award_prompt_enabled = true;
      settings.discourse_reactions_enabled = true;
      settings.npn_critique_category = String(CRITIQUE_CATEGORY_ID);
      settings.npn_critique_award_reactions =
        "award-thoughtful|award-critique|award-helped-my-work|trophy";
      settings.npn_critique_award_menu =
        "award-thoughtful:Thoughtful response|award-critique:Valuable critique|award-helped-my-work:Helped my work";
      settings.npn_critique_owner_only_awards = "award-helped-my-work";
      settings.discourse_reactions_enabled_reactions =
        "heart|award-thoughtful|award-critique|award-helped-my-work";
      settings.discourse_reactions_allow_any_emoji = false;
      this.currentUser.set("id", VIEWER_ID);
    });

    test("asks the photographer by the critic's name and offers every award", async function (assert) {
      const post = critiqueOfMyPhoto();

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert.dom(".npn-award-prompt__message").hasText(
        i18n("npn_critique_engagement.awards.prompt.ask", {
          name: "Alice Example",
        })
      );
      assert.dom(".npn-award-chips__award").exists({ count: 3 });
      assert
        .dom("[data-award='award-helped-my-work']")
        .exists("the photographer is offered the award only they can give");
      assert.dom(".npn-award-chips__note").doesNotExist();
    });

    test("falls back to the username when the critic has no name", async function (assert) {
      const post = critiqueOfMyPhoto({ name: "" });

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert.dom(".npn-award-prompt__message").includesText("alice");
    });

    test("stays out of the way of anyone but the photographer", async function (assert) {
      const post = critiqueOfMyPhoto({
        topic: {
          archived: false,
          user_id: OTHER_MEMBER_ID,
          category_id: CRITIQUE_CATEGORY_ID,
        },
      });

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert.dom(".npn-award-prompt").doesNotExist();
    });

    test("does not appear when replying to the photo itself or to your own reply", async function (assert) {
      const firstPost = critiqueOfMyPhoto({ post_number: 1 });
      const mine = critiqueOfMyPhoto({ yours: true });

      await render(
        <template>
          <NpnAwardPrompt @post={{firstPost}} />
          <NpnAwardPrompt @post={{mine}} />
        </template>
      );

      assert.dom(".npn-award-prompt").doesNotExist();
    });

    test("does not appear outside the critique category", async function (assert) {
      const post = critiqueOfMyPhoto({
        topic: { archived: false, user_id: VIEWER_ID, category_id: 999999 },
      });

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert.dom(".npn-award-prompt").doesNotExist();
    });

    test("does not appear on an archived topic or when the setting is off", async function (assert) {
      const archived = critiqueOfMyPhoto({
        topic: {
          archived: true,
          user_id: VIEWER_ID,
          category_id: CRITIQUE_CATEGORY_ID,
        },
      });

      await render(<template><NpnAwardPrompt @post={{archived}} /></template>);
      assert.dom(".npn-award-prompt").doesNotExist();

      this.siteSettings.npn_critique_award_prompt_enabled = false;
      const post = critiqueOfMyPhoto();
      await render(<template><NpnAwardPrompt @post={{post}} /></template>);
      assert.dom(".npn-award-prompt").doesNotExist();
    });

    test("warns before an award replaces a like", async function (assert) {
      const post = critiqueOfMyPhoto({
        current_user_reaction: { id: "heart", can_undo: true },
      });

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert
        .dom(".npn-award-chips__note")
        .hasText(
          i18n("npn_critique_engagement.awards.prompt.replaces_reaction")
        );
    });

    test("is hidden when a like is locked and no award can be given", async function (assert) {
      const post = critiqueOfMyPhoto({
        current_user_reaction: { id: "heart", can_undo: false },
      });

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert.dom(".npn-award-prompt").doesNotExist();
    });

    test("still shows a locked award, but it can no longer be changed", async function (assert) {
      const post = critiqueOfMyPhoto({
        current_user_reaction: { id: "award-critique", can_undo: false },
      });

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert.dom("[data-award='award-critique']").hasClass("--given");
      assert.dom("[data-award='award-critique']").isDisabled();
      assert.dom("[data-award='award-thoughtful']").isDisabled();
    });

    test("one tap gives the award and the prompt says so, without closing", async function (assert) {
      const post = critiqueOfMyPhoto();

      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-helped-my-work/toggle.json",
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

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);
      await click("[data-award='award-helped-my-work']");

      assert.strictEqual(post.current_user_reaction.id, "award-helped-my-work");
      assert.dom("[data-award='award-helped-my-work']").hasClass("--given");
      assert
        .dom("[data-award='award-helped-my-work']")
        .hasAttribute("aria-pressed", "true");
      assert.dom(".npn-award-prompt__message").hasText(
        i18n("npn_critique_engagement.awards.prompt.given", {
          name: "Alice Example",
        })
      );
    });

    test("shows the error and keeps the prompt when the award is rejected", async function (assert) {
      const post = critiqueOfMyPhoto();

      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () => response(403, { errors: ["Not allowed"] })
      );

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);
      await click("[data-award='award-critique']");

      assert.dom(".npn-award-chips__note.--error").includesText("Not allowed");
      assert.dom("[data-award='award-critique']").doesNotHaveClass("--given");
    });

    test("can be dismissed", async function (assert) {
      const post = critiqueOfMyPhoto();

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);
      await click(".npn-award-prompt__dismiss");

      assert.dom(".npn-award-prompt").doesNotExist();
    });
  }
);
