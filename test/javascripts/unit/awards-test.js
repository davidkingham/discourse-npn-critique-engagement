import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  awardCount,
  AwardFailure,
  awardMenu,
  awardReactionIds,
  awardReplacesReaction,
  canChangeAward,
  critiqueLength,
  currentAwardId,
  isTopicOwner,
  reactionCount,
  toggleAward,
} from "discourse/plugins/discourse-npn-critique-engagement/discourse/lib/awards";
import loseConnection from "../helpers/lose-connection";

// Two settings describe awards and confusing them breaks things quietly:
// the menu is what the button offers, the reaction list is what counts.
// These tests pin that split, and pin the rule that an award the reactions
// plugin would reject never reaches the modal.
const SETTINGS = {
  npn_critique_award_reactions: "award-thoughtful|award-critique|star2|trophy",
  npn_critique_award_menu:
    "award-thoughtful:Thoughtful response|award-critique:Valuable critique",
  npn_critique_owner_only_awards: "award-critique",
  discourse_reactions_enabled_reactions:
    "heart|award-thoughtful|award-critique",
  discourse_reactions_allow_any_emoji: false,
};

function settings(overrides = {}) {
  return { ...SETTINGS, ...overrides };
}

module("Unit | NPN Critique Engagement | awards", function () {
  test("the counting list keeps the legacy names", function (assert) {
    assert.deepEqual(awardReactionIds(settings()), [
      "award-thoughtful",
      "award-critique",
      "star2",
      "trophy",
    ]);
  });

  test("the menu offers only what it names, in setting order", function (assert) {
    assert.deepEqual(
      awardMenu(settings()).map((award) => [award.id, award.label]),
      [
        ["award-thoughtful", "Thoughtful response"],
        ["award-critique", "Valuable critique"],
      ]
    );
  });

  test("an owner-only award is flagged, not filtered, so callers can decide", function (assert) {
    const menu = awardMenu(settings());

    assert.false(menu[0].ownerOnly, "award-thoughtful is open to anyone");
    assert.true(menu[1].ownerOnly, "award-critique is listed as owner-only");
  });

  test("the topic owner is read from user_id, then created_by", function (assert) {
    const me = { id: 5 };

    assert.true(isTopicOwner({ topic: { user_id: 5 } }, me));
    assert.false(isTopicOwner({ topic: { user_id: 6 } }, me));
    assert.true(
      isTopicOwner({ topic: { details: { created_by: { id: 5 } } } }, me)
    );
    assert.false(
      isTopicOwner({ topic: { details: { created_by: { id: 6 } } } }, me)
    );
    assert.false(isTopicOwner({ topic: {} }, me), "an unknown owner is nobody");
    assert.false(isTopicOwner({ topic: { user_id: 5 } }, null), "anonymous");
  });

  test("an award that is not an enabled reaction is dropped, not offered", function (assert) {
    const menu = awardMenu(
      settings({
        discourse_reactions_enabled_reactions: "heart|award-critique",
      })
    );

    assert.deepEqual(
      menu.map((award) => award.id),
      ["award-critique"]
    );
  });

  test("any emoji is offerable when the reactions plugin allows it", function (assert) {
    const menu = awardMenu(
      settings({
        discourse_reactions_enabled_reactions: "heart",
        discourse_reactions_allow_any_emoji: true,
      })
    );

    assert.strictEqual(menu.length, 2);
  });

  test("an entry with no label falls back to the emoji name", function (assert) {
    const menu = awardMenu(
      settings({ npn_critique_award_menu: "award-critique" })
    );

    assert.strictEqual(menu[0].label, "award-critique");
  });

  test("counts every award on a post, legacy names included", function (assert) {
    const post = {
      reactions: [
        { id: "heart", count: 7 },
        { id: "award-thoughtful", count: 2 },
        { id: "trophy", count: 1 },
      ],
    };

    assert.strictEqual(awardCount(post, awardReactionIds(settings())), 3);
    assert.strictEqual(reactionCount(post, "award-thoughtful"), 2);
    assert.strictEqual(reactionCount(post, "award-processing"), 0);
  });

  test("a post with no reactions counts zero rather than throwing", function (assert) {
    assert.strictEqual(awardCount({}, awardReactionIds(settings())), 0);
  });

  test("a plain like is not read as an award the viewer gave", function (assert) {
    const ids = awardReactionIds(settings());

    assert.strictEqual(
      currentAwardId({ current_user_reaction: { id: "heart" } }, ids),
      null
    );
    assert.strictEqual(
      currentAwardId({ current_user_reaction: { id: "trophy" } }, ids),
      "trophy"
    );
    assert.strictEqual(currentAwardId({}, ids), null);
  });

  test("an award replaces an ordinary reaction, never another award", function (assert) {
    const ids = awardReactionIds(settings());

    assert.true(
      awardReplacesReaction({ current_user_reaction: { id: "heart" } }, ids)
    );
    assert.false(
      awardReplacesReaction({ current_user_reaction: { id: "trophy" } }, ids)
    );
    assert.false(awardReplacesReaction({}, ids));
  });

  test("an award can change only while the reaction is unlocked and the topic open", function (assert) {
    const open = { topic: {}, likeAction: { canToggle: true } };

    assert.true(canChangeAward(open));
    assert.false(canChangeAward({ ...open, topic: { archived: true } }));
    assert.false(
      canChangeAward({
        ...open,
        current_user_reaction: { id: "heart", can_undo: false },
      })
    );
    assert.false(canChangeAward({ topic: {} }));
    assert.false(canChangeAward(null));
  });

  test("a critique's length counts the critic's words, not what they quoted", function (assert) {
    assert.strictEqual(critiqueLength("<p>Lovely   light.</p>"), 13);
    assert.strictEqual(
      critiqueLength(
        '<aside class="quote"><blockquote><p>A long quoted passage.</p></blockquote></aside><p>Agreed.</p>'
      ),
      7
    );
    assert.strictEqual(critiqueLength(""), 0);
    assert.strictEqual(critiqueLength(undefined), 0);
  });
});

module(
  "Unit | NPN Critique Engagement | an award without an answer",
  function (hooks) {
    setupTest(hooks);

    hooks.beforeEach(function (assert) {
      // The forum's side: what it has, and what becomes of each request.
      const forum = (this.forum = { award: null, toggle: "ok", look: "ok" });
      const reply = (how, request) => {
        if (how === "lost") {
          return loseConnection(request);
        }
        if (how === "silent") {
          return new Promise(() => {});
        }
        return how === "ok"
          ? response({
              reactions: [],
              current_user_reaction: forum.award && { id: forum.award },
            })
          : how;
      };
      const press = (award) =>
        (forum.award = forum.award === award ? null : award);

      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/:award/toggle.json",
        (request) => {
          assert.step("toggle");
          const answerLost = forum.toggle === "answer lost";
          if (forum.toggle === "sent twice") {
            forum.toggle = "ok";
            press(request.params.award);
          }
          if (answerLost || forum.toggle === "ok") {
            press(request.params.award);
          }
          return reply(answerLost ? "lost" : forum.toggle, request);
        }
      );
      pretender.get("/posts/42.json", (request) => {
        assert.step("look");
        return reply(forum.look, request);
      });

      this.post = { id: 42, reactions: [], current_user_reaction: null };
      this.events = { trigger: () => assert.step("changed") };
      this.press = (award = "award-critique") =>
        toggleAward(this.post, award, this.events);
      this.failedPress = async (award) => {
        try {
          await this.press(award);
        } catch (error) {
          return new AwardFailure(error, this.post).message;
        }
      };
      this.shown = () => this.post.current_user_reaction?.id ?? null;
    });

    test("an award that arrived counts, though its answer was lost", async function (assert) {
      this.forum.toggle = "answer lost";
      await this.press();
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["toggle", "look", "changed"]);

      await this.press();
      assert.strictEqual(this.shown(), null, "and it can be taken back");
      assert.verifySteps(["toggle", "look", "changed"]);
    });

    test("an award that didn't arrive isn't shown, and the next press gives it", async function (assert) {
      this.forum.toggle = "lost";
      assert.true((await this.failedPress()).includes("hasn't been saved"));
      assert.strictEqual(this.shown(), null);
      assert.verifySteps(["toggle", "look"]);

      this.forum.toggle = "ok";
      await this.press();
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["look", "toggle", "changed"]);

      this.forum.toggle = "lost";
      assert.true(
        (await this.failedPress()).includes("hasn't been taken back")
      );
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["toggle", "look"]);
    });

    test("while the forum can't be asked, a second press doesn't take the award away", async function (assert) {
      this.forum.toggle = "answer lost";
      this.forum.look = "lost";
      assert.true((await this.failedPress()).includes("may not be saved"));
      assert.strictEqual(this.shown(), null, "nobody knows yet");
      assert.verifySteps(["toggle", "look"]);

      assert.true((await this.failedPress()).includes("may not be saved"));
      assert.verifySteps(["look", "look"], "it isn't sent again blindly");

      this.forum.toggle = this.forum.look = "ok";
      await this.press();
      assert.strictEqual(this.forum.award, "award-critique");
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["look", "changed"]);
    });

    test("nor when the award turned up on the page just before that press", async function (assert) {
      this.forum.toggle = "answer lost";
      this.forum.look = "lost";
      await this.failedPress();
      this.post.current_user_reaction = { id: "award-critique" };

      this.forum.toggle = this.forum.look = "ok";
      await this.press();
      assert.strictEqual(this.forum.award, "award-critique");

      await this.press();
      assert.strictEqual(this.forum.award, null, "the one after that does");
      assert.verifySteps([
        "toggle",
        "look",
        "look",
        "changed",
        "toggle",
        "changed",
      ]);
    });

    test("nor when the lost press gets there between the look and the next one", async function (assert) {
      this.forum.toggle = "lost";
      await this.failedPress();

      this.forum.toggle = "ok";
      pretender.get("/posts/42.json", () => {
        const before = response({ current_user_reaction: null });
        this.forum.award = "award-critique";
        return before;
      });
      await this.press();
      assert.strictEqual(this.forum.award, "award-critique");
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["toggle", "look", "toggle", "toggle", "changed"]);
    });

    test("an award that another tab gave or took back isn't undone by a press that means the same", async function (assert) {
      this.forum.award = "award-critique";
      await this.press();
      assert.strictEqual(this.forum.award, "award-critique");
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["toggle", "toggle", "changed"]);

      this.forum.award = null;
      await this.press();
      assert.strictEqual(this.forum.award, null, "nor when it is taken back");
      assert.strictEqual(this.shown(), null);
      assert.verifySteps(["toggle", "toggle", "changed"]);
    });

    test("an award that the browser sent twice is there in the end", async function (assert) {
      this.forum.toggle = "sent twice";
      await this.press();
      assert.strictEqual(this.forum.award, "award-critique");
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["toggle", "toggle", "changed"]);

      this.forum.toggle = "sent twice";
      await this.press();
      assert.strictEqual(this.forum.award, null, "so is taking it back");
      assert.verifySteps(["toggle", "toggle", "changed"]);
    });

    test("an award that can't be put back isn't shown", async function (assert) {
      let answered = false;
      pretender.put(
        "/discourse-reactions/posts/42/custom-reactions/award-critique/toggle.json",
        () => {
          assert.step("toggle");
          if (answered) {
            return response(429, { errors: ["Too many"] });
          }
          answered = true;
          // The page heard of the award before the second request took it away.
          this.post.current_user_reaction = { id: "award-critique" };
          return response({ reactions: [], current_user_reaction: null });
        }
      );
      assert.true((await this.failedPress()).includes("Too many"));
      assert.strictEqual(this.shown(), null);
      assert.verifySteps(["toggle", "toggle"]);
    });

    test("an empty answer is no answer", async function (assert) {
      this.forum.award = "award-critique";
      this.forum.toggle = [200, {}, ""];
      await this.press();
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["toggle", "look", "changed"]);
    });

    test("an award that turned up on the page while the forum was asked counts", async function (assert) {
      this.forum.toggle = "answer lost";
      pretender.get("/posts/42.json", (request) => {
        this.post.current_user_reaction = { id: "award-critique" };
        return loseConnection(request);
      });
      await this.press();
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps(["toggle", "changed"]);
    });

    test("after an award was taken back unnoticed, the next press gives it", async function (assert) {
      await this.press();
      this.forum.toggle = "answer lost";
      this.forum.look = "lost";
      assert.true((await this.failedPress()).includes("may not be taken back"));
      this.post.current_user_reaction = null;

      this.forum.toggle = this.forum.look = "ok";
      await this.press();
      assert.strictEqual(this.forum.award, "award-critique");
      assert.strictEqual(this.shown(), "award-critique");
      assert.verifySteps([
        "toggle",
        "changed",
        "toggle",
        "look",
        "look",
        "toggle",
        "changed",
      ]);
    });

    test("a gateway's error page is no answer either", async function (assert) {
      this.forum.toggle = [
        504,
        { "Content-Type": "text/html" },
        "<h1>Gateway Timeout</h1>",
      ];
      assert.true((await this.failedPress()).includes("hasn't been saved"));
      assert.verifySteps(["toggle", "look"]);
    });

    test("the forum's own no is shown as it is", async function (assert) {
      this.forum.toggle = response(403, { errors: ["Too late to change it"] });
      assert.true((await this.failedPress()).includes("Too late to change it"));
      assert.verifySteps(["toggle"]);
    });

    test("a silent connection is given up", async function (assert) {
      const clock = sinon.useFakeTimers({
        toFake: ["setTimeout", "clearTimeout"],
      });
      try {
        this.forum.toggle = this.forum.look = "silent";
        const message = this.failedPress();
        await clock.tickAsync(19000);
        assert.verifySteps(["toggle"], "a slow one gets its time");
        await clock.tickAsync(1000);
        assert.verifySteps(["look"]);
        await clock.tickAsync(20000);
        assert.true((await message).includes("may not be saved"));
      } finally {
        clock.restore();
      }
    });

    test("the message goes once the award turns up", async function (assert) {
      const failure = new AwardFailure(
        { jqXHR: { responseJSON: { message: "Please try again" } } },
        this.post
      );
      assert.strictEqual(failure.message, "Please try again");

      this.post.current_user_reaction = { id: "award-critique" };
      assert.strictEqual(failure.message, null);
    });
  }
);
