import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import NpnCritiqueOutreach from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-critique-outreach";

const MEMBER_ID = 321;

function outreachModel() {
  return {
    rows: [
      {
        user_id: MEMBER_ID,
        username: "riverlight",
        avatar_template: "/letter_avatar_proxy/v4/letter/r/f475e1/{size}.png",
        tier: "priority_outreach",
        created_topics: 9,
        topics_replied: 1,
        top_tags: [],
        last_outreach: null,
        claim: null,
      },
    ],
    welcome_rows: [],
    excluded_rows: [],
  };
}

module(
  "Integration | Component | NPN Critique Engagement | outreach",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.currentUser.set("username", "moderator");

      pretender.get(
        `/admin/plugins/critique-engagement/outreach/${MEMBER_ID}/notes`,
        () => response({ notes: [] })
      );
    });

    test("the note form opens as a multi-line field", async function (assert) {
      const model = outreachModel();
      await render(
        <template><NpnCritiqueOutreach @model={{model}} /></template>
      );

      await click(".npn-admin-outreach__toggle");

      assert
        .dom(".npn-admin-outreach__detail [data-name='note']")
        .hasAttribute("data-control-type", "textarea");
      assert
        .dom(".npn-admin-outreach__detail textarea[name='note']")
        .hasAttribute("placeholder", "What did you say, and where?");
    });

    test("an empty note is refused and a written one is saved", async function (assert) {
      let posted = null;
      pretender.post(
        "/admin/plugins/critique-engagement/outreach/notes",
        (request) => {
          posted = new URLSearchParams(request.requestBody);
          return response({
            id: 1,
            note: posted.get("note"),
            staff_username: "moderator",
            created_at: "2026-12-21T12:00:00Z",
          });
        }
      );

      const model = outreachModel();
      await render(
        <template><NpnCritiqueOutreach @model={{model}} /></template>
      );
      await click(".npn-admin-outreach__toggle");

      await formKit(".npn-admin-outreach__detail form").submit();
      assert.strictEqual(posted, null, "nothing is sent without a note");
      assert
        .dom(".npn-admin-outreach__detail .form-kit__errors")
        .exists("the required note shows an error");

      await formKit(".npn-admin-outreach__detail form")
        .field("note")
        .fillIn("Sent a DM about the forest series.");
      await formKit(".npn-admin-outreach__detail form").submit();

      assert.strictEqual(
        posted?.get("note"),
        "Sent a DM about the forest series.",
        "the note is posted"
      );
      assert.strictEqual(posted?.get("user_id"), String(MEMBER_ID));
      assert
        .dom(".npn-admin-outreach__note-text")
        .hasText("Sent a DM about the forest series.");
    });
  }
);
