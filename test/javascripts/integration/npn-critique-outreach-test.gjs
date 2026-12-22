import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import NpnCritiqueOutreach from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-critique-outreach";

const MEMBER_ID = 321;

function outreachModel() {
  return {
    rows: [],
    welcome_rows: [
      {
        user_id: MEMBER_ID,
        username: "newcomer",
        avatar_template: "/letter_avatar_proxy/v4/letter/n/3be4f8/{size}.png",
        tier: "new_member",
        created_topics: 1,
        topics_replied: 4,
        top_tags: [],
        last_outreach: null,
        claim: null,
      },
    ],
    excluded_rows: [],
  };
}

module(
  "Integration | Component | NPN Critique Engagement | outreach queue",
  function (hooks) {
    setupRenderingTest(hooks);

    test("logs a contact with a new member", async function (assert) {
      let posted;
      pretender.get(
        `/admin/plugins/critique-engagement/outreach/${MEMBER_ID}/notes`,
        () => response({ notes: [] })
      );
      pretender.post(
        "/admin/plugins/critique-engagement/outreach/notes",
        (request) => {
          posted = parsePostData(request.requestBody);
          return response(201, {
            id: 1,
            note: posted.note,
            staff_username: "moderator",
            created_at: "2026-12-22T00:00:00.000Z",
          });
        }
      );

      const model = outreachModel();
      await render(
        <template><NpnCritiqueOutreach @model={{model}} /></template>
      );
      await click(".npn-admin-outreach__toggle");

      assert
        .dom(".npn-admin-outreach__detail textarea")
        .exists("opens the note form");

      await fillIn(
        ".npn-admin-outreach__detail textarea",
        "Sent a welcome message"
      );
      await click(".npn-admin-outreach__detail .form-kit__button");

      assert.strictEqual(posted.user_id, String(MEMBER_ID));
      assert.strictEqual(posted.note, "Sent a welcome message");
      assert
        .dom(".npn-admin-outreach__note-text")
        .hasText("Sent a welcome message", "adds it to the contact log");
    });
  }
);
