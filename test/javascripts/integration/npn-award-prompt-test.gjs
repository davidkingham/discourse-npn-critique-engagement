import { tracked } from "@glimmer/tracking";
import { trackedObject } from "@ember/reactive/collections";
import Service from "@ember/service";
import {
  click,
  find,
  focus,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import NpnAwardPrompt from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-award-prompt";
import loseConnection from "../helpers/lose-connection";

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

// The reply the prompt sits in. Only what the prompt reads: how much has
// been written, and a way to close it.
class FakeComposer extends Service {
  @tracked model = null;
  cancelled = 0;

  cancelComposer() {
    this.cancelled++;
  }
}

function awardGiven(awardId) {
  return response({
    reactions: [{ id: awardId, type: "emoji", count: 1 }],
    current_user_reaction: { id: awardId, type: "emoji", can_undo: true },
    current_user_used_main_reaction: false,
    reaction_users_count: 1,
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

      this.owner.unregister("service:composer");
      this.owner.register("service:composer", FakeComposer);
      this.composer = this.owner.lookup("service:composer");
      this.composer.model = trackedObject({ replyLength: 0 });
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
        i18n("npn_critique_engagement.awards.prompt.given_no_reply", {
          name: "Alice Example",
        }),
        "the reply is still empty, so it says no reply is needed"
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

    test("can be dismissed, and the keyboard goes on to the writing box", async function (assert) {
      const post = critiqueOfMyPhoto();

      await render(
        <template>
          <div id="reply-control">
            <NpnAwardPrompt @post={{post}} />
            <textarea class="d-editor-input"></textarea>
          </div>
        </template>
      );
      await focus(".npn-award-prompt__dismiss");
      await click(".npn-award-prompt__dismiss");

      assert.dom(".npn-award-prompt").doesNotExist();
      assert.dom(".d-editor-input").isFocused();
    });

    test("with a touch screen, dismissing it leaves the on-screen keyboard closed", async function (assert) {
      const post = critiqueOfMyPhoto();
      sinon
        .stub(this.owner.lookup("service:capabilities"), "touchFirst")
        .value(true);

      await render(
        <template>
          <div id="reply-control">
            <span class="action-title" role="heading">Alice</span>
            <textarea class="d-editor-input"></textarea>
            <NpnAwardPrompt @post={{post}} />
          </div>
        </template>
      );
      await focus(".npn-award-prompt__dismiss");
      await click(".npn-award-prompt__dismiss");

      assert.dom(".action-title").isFocused();
    });

    test("reads the question aloud, and then what became of the award", async function (assert) {
      const post = critiqueOfMyPhoto();
      const words = (key, name = "Alice Example") =>
        i18n(`npn_critique_engagement.awards.prompt.${key}`, { name });
      const heard = () =>
        this.owner
          .lookup("service:a11y")
          .announcementHistory.map(({ text }) => text);
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () => awardGiven("award-critique")
      );
      const state = trackedObject({ post });

      await render(
        <template><NpnAwardPrompt @post={{state.post}} /></template>
      );
      assert.deepEqual(heard(), [words("ask")]);

      await click("[data-award='award-critique']");
      assert.deepEqual(heard().slice(1), [words("given_no_reply")]);

      state.post = critiqueOfMyPhoto({ id: 43, name: "Bob Example" });
      await settled();
      assert.deepEqual(
        heard().slice(2),
        [words("ask", "Bob Example")],
        "the reply went on to another critique"
      );

      state.post = post;
      await settled();
      assert.strictEqual(heard().length, 3, "there is nothing left to ask");
    });

    test("a lost connection stays with the critique that was pressed", async function (assert) {
      const alice = critiqueOfMyPhoto();
      let loseIt;
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        (request) => {
          loseIt = () => loseConnection(request);
          return new Promise(() => {});
        }
      );
      pretender.get("/posts/42.json", loseConnection);
      const state = trackedObject({ post: alice });

      await render(
        <template><NpnAwardPrompt @post={{state.post}} /></template>
      );
      const pressed = click("[data-award='award-critique']");
      await waitFor(".npn-award-chips__award.disabled");

      state.post = critiqueOfMyPhoto({ id: 43, name: "Bob Example" });
      // The reply went on to another critique.
      await waitUntil(() => !find(".npn-award-chips__award.disabled"));

      loseIt();
      await pressed;
      await settled();
      assert.dom(".npn-award-chips__note.--error").doesNotExist();

      state.post = alice;
      await settled();
      assert.dom(".npn-award-chips__note.--error").exists();
    });

    test("once an award is given into an empty reply, it offers to close the reply", async function (assert) {
      const post = critiqueOfMyPhoto();
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () => awardGiven("award-critique")
      );

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert
        .dom(".npn-award-prompt__close-reply")
        .doesNotExist("nothing to close for before an award is given");

      await click("[data-award='award-critique']");

      assert.dom(".npn-award-prompt__message").hasText(
        i18n("npn_critique_engagement.awards.prompt.given_no_reply", {
          name: "Alice Example",
        })
      );

      await click(".npn-award-prompt__close-reply");

      assert.strictEqual(
        this.composer.cancelled,
        1,
        "the button closes the reply"
      );
    });

    test("goes back to the usual words while the photographer is writing", async function (assert) {
      const post = critiqueOfMyPhoto();
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () => awardGiven("award-critique")
      );

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);
      await click("[data-award='award-critique']");
      assert.dom(".npn-award-prompt__close-reply").exists();

      this.composer.model.replyLength = 24;
      await settled();

      assert
        .dom(".npn-award-prompt__close-reply")
        .doesNotExist("the offer goes once a reply is being written");
      assert.dom(".npn-award-prompt__message").hasText(
        i18n("npn_critique_engagement.awards.prompt.given", {
          name: "Alice Example",
        })
      );
      assert.dom("[data-award='award-critique']").hasClass("--given");
    });

    test("an award given before the reply opened leaves the photographer to write", async function (assert) {
      const post = critiqueOfMyPhoto({
        current_user_reaction: { id: "award-critique", can_undo: true },
      });

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);

      assert.dom(".npn-award-prompt__message").hasText(
        i18n("npn_critique_engagement.awards.prompt.given", {
          name: "Alice Example",
        }),
        "they opened Reply to write, so they aren't told no reply is needed"
      );
      assert.dom(".npn-award-prompt__close-reply").doesNotExist();
      assert.dom("[data-award='award-critique']").hasClass("--given");
    });

    test("changing an earlier award in the reply counts as giving it here", async function (assert) {
      const post = critiqueOfMyPhoto({
        current_user_reaction: { id: "award-critique", can_undo: true },
      });
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-helped-my-work/toggle.json",
        () => awardGiven("award-helped-my-work")
      );

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);
      assert.dom(".npn-award-prompt__close-reply").doesNotExist();

      await click("[data-award='award-helped-my-work']");

      assert.dom(".npn-award-prompt__message").hasText(
        i18n("npn_critique_engagement.awards.prompt.given_no_reply", {
          name: "Alice Example",
        })
      );
      assert.dom(".npn-award-prompt__close-reply").exists();
    });

    test("offers no close button outside a reply", async function (assert) {
      const post = critiqueOfMyPhoto();
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () => awardGiven("award-critique")
      );
      this.composer.model = null;

      await render(<template><NpnAwardPrompt @post={{post}} /></template>);
      await click("[data-award='award-critique']");

      assert.dom("[data-award='award-critique']").hasClass("--given");
      assert.dom(".npn-award-prompt__close-reply").doesNotExist();
    });
  }
);
