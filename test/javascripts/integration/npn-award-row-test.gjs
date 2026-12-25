import { trackedObject } from "@ember/reactive/collections";
import {
  click,
  find,
  focus,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import NpnAwardRow from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-award-row";
import loseConnection from "../helpers/lose-connection";

const CRITIQUE_CATEGORY_ID = 87;
const VIEWER_ID = 12;
const PHOTOGRAPHER_ID = 500;
const CRITIC_ID = 777;

const LONG_CRITIQUE = `<p>${"A considered point about the light. ".repeat(12)}</p>`;

// A substantive critique of somebody else's photo, read by a third member.
// Tracked, because the row has to re-render when the toggle endpoint's
// answer is copied back onto the post, as the real post model does.
function critique(attrs = {}) {
  return trackedObject({
    id: 42,
    post_number: 3,
    post_type: 1,
    yours: false,
    user_id: CRITIC_ID,
    cooked: LONG_CRITIQUE,
    topic: {
      archived: false,
      user_id: PHOTOGRAPHER_ID,
      category_id: CRITIQUE_CATEGORY_ID,
    },
    reactions: [],
    current_user_reaction: null,
    likeAction: { canToggle: true },
    ...attrs,
  });
}

module(
  "Integration | Component | NPN Critique Engagement | award row",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      const settings = this.siteSettings;
      settings.npn_critique_engagement_enabled = true;
      settings.npn_critique_award_row_enabled = true;
      settings.npn_critique_award_row_min_length = 300;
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

    test("asks a reader under a substantive critique, without the owner-only award", async function (assert) {
      const post = critique();

      await render(<template><NpnAwardRow @post={{post}} /></template>);

      assert
        .dom(".npn-award-row__message")
        .hasText(i18n("npn_critique_engagement.awards.row.ask"));
      assert.dom(".npn-award-chips__award").exists({ count: 2 });
      assert
        .dom("[data-award='award-helped-my-work']")
        .doesNotExist("only the photographer can say it helped their work");
    });

    test("reads the post from the outlet arguments too", async function (assert) {
      const outletArgs = { post: critique() };

      await render(
        <template><NpnAwardRow @outletArgs={{outletArgs}} /></template>
      );

      assert.dom(".npn-award-row").exists();
    });

    test("offers the photographer the award only they can give", async function (assert) {
      const post = critique({
        topic: {
          archived: false,
          user_id: VIEWER_ID,
          category_id: CRITIQUE_CATEGORY_ID,
        },
      });

      await render(<template><NpnAwardRow @post={{post}} /></template>);

      assert.dom(".npn-award-chips__award").exists({ count: 3 });
      assert.dom("[data-award='award-helped-my-work']").exists();
    });

    test("leaves short replies alone", async function (assert) {
      const post = critique({ cooked: "<p>Lovely light, nice shot!</p>" });

      await render(<template><NpnAwardRow @post={{post}} /></template>);

      assert.dom(".npn-award-row").doesNotExist();
    });

    test("does not count quoted text towards a critique's length", async function (assert) {
      const post = critique({
        cooked: `<aside class="quote"><blockquote>${LONG_CRITIQUE}</blockquote></aside><p>Agreed.</p>`,
      });

      await render(<template><NpnAwardRow @post={{post}} /></template>);

      assert.dom(".npn-award-row").doesNotExist();
    });

    test("follows the minimum length setting", async function (assert) {
      this.siteSettings.npn_critique_award_row_min_length = 10;
      const post = critique({ cooked: "<p>Lovely light, nice shot!</p>" });

      await render(<template><NpnAwardRow @post={{post}} /></template>);

      assert.dom(".npn-award-row").exists();
    });

    test("skips the photo, the viewer's own critique and the photographer's replies", async function (assert) {
      const photo = critique({ post_number: 1 });
      const mine = critique({ yours: true, user_id: VIEWER_ID });
      const photographerReply = critique({ user_id: PHOTOGRAPHER_ID });
      const smallAction = critique({ post_type: 3 });

      await render(
        <template>
          <NpnAwardRow @post={{photo}} />
          <NpnAwardRow @post={{mine}} />
          <NpnAwardRow @post={{photographerReply}} />
          <NpnAwardRow @post={{smallAction}} />
        </template>
      );

      assert.dom(".npn-award-row").doesNotExist();
    });

    test("does not appear outside the critique category, on archived topics or when switched off", async function (assert) {
      const elsewhere = critique({
        topic: {
          archived: false,
          user_id: PHOTOGRAPHER_ID,
          category_id: 999999,
        },
      });
      const archived = critique({
        topic: {
          archived: true,
          user_id: PHOTOGRAPHER_ID,
          category_id: CRITIQUE_CATEGORY_ID,
        },
      });

      await render(
        <template>
          <NpnAwardRow @post={{elsewhere}} />
          <NpnAwardRow @post={{archived}} />
        </template>
      );
      assert.dom(".npn-award-row").doesNotExist();

      this.siteSettings.npn_critique_award_row_enabled = false;
      const post = critique();
      await render(<template><NpnAwardRow @post={{post}} /></template>);
      assert.dom(".npn-award-row").doesNotExist();
    });

    test("is hidden when a like is locked and no award can be given", async function (assert) {
      const post = critique({
        current_user_reaction: { id: "heart", can_undo: false },
      });

      await render(<template><NpnAwardRow @post={{post}} /></template>);

      assert.dom(".npn-award-row").doesNotExist();
    });

    test("warns before an award replaces a like", async function (assert) {
      const post = critique({
        current_user_reaction: { id: "heart", can_undo: true },
      });

      await render(<template><NpnAwardRow @post={{post}} /></template>);

      assert.dom(".npn-award-chips__note").exists();
    });

    test("one tap gives the award and the row says so", async function (assert) {
      const post = critique();

      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () =>
          response({
            reactions: [{ id: "award-critique", type: "emoji", count: 1 }],
            current_user_reaction: {
              id: "award-critique",
              type: "emoji",
              can_undo: true,
            },
            current_user_used_main_reaction: false,
            reaction_users_count: 1,
          })
      );

      await render(<template><NpnAwardRow @post={{post}} /></template>);
      await click("[data-award='award-critique']");

      assert.strictEqual(post.current_user_reaction.id, "award-critique");
      assert.dom(".npn-award-row").hasClass("--given");
      assert.dom("[data-award='award-critique']").hasClass("--given");
      assert
        .dom(".npn-award-row__message")
        .hasText(i18n("npn_critique_engagement.awards.row.given"));
    });

    test("an award is read aloud, and the keyboard stays on its button", async function (assert) {
      const post = critique();
      let answer;
      let asked = 0;
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () => {
          asked++;
          return new Promise((resolve) => {
            answer = (current_user_reaction) =>
              resolve(response({ reactions: [], current_user_reaction }));
          });
        }
      );
      const heard = () =>
        this.owner
          .lookup("service:a11y")
          .announcementHistory.map(({ text }) => text);

      await render(<template><NpnAwardRow @post={{post}} /></template>);
      const chip = find("[data-award='award-critique']");
      await focus(chip);

      const pressed = triggerKeyEvent(chip, "keydown", "Enter");
      await waitUntil(() => asked);
      assert.dom(chip).hasClass("disabled", "it looks off while it saves");
      assert.dom(chip).isFocused("but it still has the keyboard");
      assert.deepEqual(heard(), [], "nothing is said before it is saved");
      answer({ id: "award-critique", type: "emoji", can_undo: true });
      await pressed;

      assert.dom(chip).isFocused().hasAria("pressed", "true");
      assert.dom(chip).doesNotHaveClass("disabled");
      assert.deepEqual(heard(), [
        i18n("npn_critique_engagement.awards.row.given"),
      ]);

      await triggerEvent(chip, "keydown", { key: "Enter", repeat: true });
      assert.strictEqual(asked, 1, "a key held down doesn't take it back");

      const takenBack = click(chip);
      await waitUntil(() => asked === 2);
      answer(null);
      await takenBack;
      assert.dom(chip).isFocused().hasAria("pressed", "false");
      assert.strictEqual(
        heard().at(-1),
        i18n("npn_critique_engagement.awards.taken_back")
      );
    });

    test("after a lost connection the buttons come back and say so", async function (assert) {
      const post = critique();
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        loseConnection
      );
      pretender.get("/posts/42.json", loseConnection);

      await render(<template><NpnAwardRow @post={{post}} /></template>);
      const chip = find("[data-award='award-critique']");
      await focus(chip);
      await click(chip);

      assert
        .dom(".npn-award-chips__note.--error")
        .hasText(
          i18n("npn_critique_engagement.awards.no_answer.maybe_not_saved")
        )
        .hasAttribute("role", "alert", "it is read aloud");
      assert.dom(chip).isFocused().doesNotHaveClass("disabled");
      assert.dom(chip).hasAria("pressed", "false");

      // The forum tells the page about every change once it is connected again.
      post.current_user_reaction = { id: "award-critique", can_undo: true };
      await settled();
      assert.dom(chip).hasAria("pressed", "true");
      assert
        .dom(".npn-award-chips__note")
        .doesNotExist("nothing is left to try again");
    });
  }
);
