import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { alertChannel } from "discourse/lib/desktop-notifications";
import {
  keyValueStore,
  pendingRestoreKey,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";
import { capabilities } from "discourse/services/capabilities";
import {
  acceptance,
  loggedInUser,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Push recovery", function (needs) {
  needs.user();

  test("mobile alerts reach only the primary tab during a pending restore", async function (assert) {
    await visit("/");
    const user = loggedInUser();
    const notify = () =>
      publishToMessageBus(alertChannel(user), {
        translated_title: "Mention",
        excerpt: "Hello",
        post_url: "/t/123",
      });
    sinon.stub(capabilities, "isMobileDevice").get(() => true);
    sinon.stub(capabilities, "supportsServiceWorker").get(() => true);
    sinon.stub(document, "hidden").get(() => false);
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    let primaryTab = false;
    const showNotification = sinon.stub().resolves();
    const active = {
      postMessage() {
        navigator.serviceWorker.dispatchEvent(
          new MessageEvent("message", { data: { primaryTab } })
        );
      },
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ active, showNotification }));
    const choice = userSubscriptionKey(user);
    const pending = pendingRestoreKey(user);
    try {
      keyValueStore.setItem(pending, "true");
      await notify();
      assert.true(
        showNotification.notCalled,
        "a pending marker alone is not consent"
      );
      keyValueStore.setItem(choice, "subscribed");
      await notify();
      assert.true(showNotification.notCalled, "a secondary tab stays silent");
      primaryTab = true;
      user.updateDoNotDisturbStatus(new Date(Date.now() + 60000).toISOString());
      await notify();
      assert.true(showNotification.notCalled, "Do Not Disturb stays silent");
      user.updateDoNotDisturbStatus(null);
      await notify();
      assert.true(
        showNotification.calledOnceWith(
          "Mention",
          sinon.match({ body: "Hello" })
        ),
        "the primary tab shows the worker fallback"
      );
      keyValueStore.remove(pending);
      await notify();
      assert.true(
        showNotification.calledOnce,
        "successful recovery ends the fallback"
      );
    } finally {
      user.updateDoNotDisturbStatus(null);
      keyValueStore.remove(choice);
      keyValueStore.remove(pending);
    }
  });
});
