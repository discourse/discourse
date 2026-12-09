import { destroy } from "@ember/destroyable";
import { run as runLoop } from "@ember/runloop";
import { isSettled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import SelectAnnouncer from "discourse/ui-kit/select/-internals/coordinators/select-announcer";
import SelectEngine from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** A promise with its resolve and reject exposed, so a test controls when work settles. */
function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}
module(
  "Unit | ui-kit | select | SelectAnnouncer | reveal reports",
  function (hooks) {
    setupTest(hooks);

    const A = { id: 1, name: "One" };
    const B = { id: 2, name: "Two" };

    test("closing after a due reveal clears the completion debt", async function (assert) {
      const gate = deferred();
      let due = false;
      let calls = 0;
      const engine = new SelectEngine({
        load: () =>
          ++calls === 1 ? { options: [A], hasMore: true } : gate.promise,
      });
      const announce = sinon.spy();
      const announcer = new SelectAnnouncer({
        a11y: { announce },
        engine,
        getActiveOptionKey: () => null,
        reannounceActive: () => false,
        getShouldSuppressEntryCount: () => false,
        isRevealDue: () => due,
      });
      await engine.loadOptions(engine.loadContext);
      engine.revealMore();
      const pending = engine.loadOptions(engine.loadContext);
      announcer.announceReveal();
      assert.false(announce.called, "a reveal says nothing before it is due");
      due = true;
      announcer.announceReveal();
      assert.true(
        announce.calledWith(i18n("d_select.loading_more")),
        "a reveal announces its start once it is due"
      );
      announcer.releaseSession();
      gate.resolve({ options: [B], hasMore: false });
      await pending;
      announcer.announceReveal();
      assert.false(
        announce.calledWith(i18n("d_select.loading_complete")),
        "the interrupted announcement owes no completion"
      );
      destroy(announcer);
    });

    for (const cleanup of ["close", "teardown"]) {
      test(`${cleanup} clears a reported reveal's completion debt`, async function (assert) {
        const gate = deferred();
        let calls = 0;
        const engine = new SelectEngine({
          load: () =>
            ++calls === 1 ? { options: [A], hasMore: true } : gate.promise,
        });
        const announce = sinon.spy();
        const announcer = new SelectAnnouncer({
          a11y: { announce },
          engine,
          getActiveOptionKey: () => null,
          reannounceActive: () => false,
          getShouldSuppressEntryCount: () => false,
          isRevealDue: () => true,
        });
        await engine.loadOptions(engine.loadContext);
        engine.revealMore();
        const pending = engine.loadOptions(engine.loadContext);
        announcer.announceReveal();
        assert.true(
          announce.calledWith(i18n("d_select.loading_more")),
          "the due reveal was reported"
        );
        runLoop(() => {
          if (cleanup === "close") {
            announcer.releaseSession();
          } else {
            destroy(announcer);
          }
        });
        assert.true(isSettled(), "the reveal report leaves no timer behind");
        gate.resolve({ options: [B], hasMore: false });
        await pending;
        if (cleanup === "close") {
          announcer.announceReveal();
        }
        assert.false(
          announce.calledWith(i18n("d_select.loading_complete")),
          "the interrupted reveal owes no completion"
        );
        destroy(announcer);
      });
    }
  }
);
