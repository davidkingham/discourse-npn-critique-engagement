import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import KeyValueStore from "discourse/lib/key-value-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import NpnPicksAnnouncement from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-picks-announcement";

const BANNER = ".npn-picks-announcement";

module(
  "Integration | Component | NPN Critique Engagement | picks announcement",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.site = getOwner(this).lookup("service:site");
      this.store = new KeyValueStore("npn_critique_");
      this.store.abandonLocal();
    });

    hooks.afterEach(function () {
      this.store.abandonLocal();
    });

    test("stays closed for that year only", async function (assert) {
      this.site.set("npn_editors_picks_announcement", {
        year: 2026,
        photos: ["/images/avatar.png", "/images/avatar.png"],
      });
      await render(<template><NpnPicksAnnouncement /></template>);

      assert.dom(`${BANNER}__title`).includesText("2026");
      assert.dom(`${BANNER}__print`).exists({ count: 2 });

      await click(`${BANNER}__close`);
      assert.dom(BANNER).doesNotExist();

      await render(<template><NpnPicksAnnouncement /></template>);
      assert.dom(BANNER).doesNotExist("it is remembered");

      this.site.set("npn_editors_picks_announcement", {
        year: 2027,
        photos: [],
      });
      await render(<template><NpnPicksAnnouncement /></template>);
      assert.dom(`${BANNER}__title`).includesText("2027");
    });

    test("nothing shows without news", async function (assert) {
      await render(<template><NpnPicksAnnouncement /></template>);
      assert.dom(BANNER).doesNotExist();
    });
  }
);
