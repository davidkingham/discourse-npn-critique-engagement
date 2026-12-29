import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import KeyValueStore from "discourse/lib/key-value-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import NpnCritiqueNudgeBanner from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-critique-nudge-banner";

const MESSAGE = ".npn-critique-nudge__message";

module(
  "Integration | Component | NPN Critique Engagement | give-and-take reminder",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.currentUser = getOwner(this).lookup("service:current-user");
      this.store = new KeyValueStore("npn_critique_");
      this.store.abandonLocal();
    });

    hooks.afterEach(function () {
      this.store.abandonLocal();
    });

    for (const [created_topics, words] of [
      [1, "You've shared 1 photo and critiqued 0 recently."],
      [4, "You've shared 4 photos and critiqued 0 recently."],
    ]) {
      test(`counts ${created_topics} in words that fit`, async function (assert) {
        this.currentUser.set("npn_critique_nudge", {
          created_topics,
          topics_replied: 0,
        });

        await render(
          <template><NpnCritiqueNudgeBanner @visible={{true}} /></template>
        );

        assert.dom(MESSAGE).includesText(words);
        assert.strictEqual(
          this.owner.lookup("service:a11y").announcementHistory.at(-1).text,
          document.querySelector(MESSAGE).textContent,
          "it is read aloud, too"
        );
      });
    }
  }
);
