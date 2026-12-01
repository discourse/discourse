import { settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  publishToMessageBus,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";

const REFRESHED = {
  settings: {
    above_site_header: "Above Site Header",
  },
  creatives: {
    "Above Site Header": {
      html: "<div class='h-refreshed'>REFRESHED</div>",
      category_ids: [],
    },
  },
};

function creativesTracker(body = REFRESHED) {
  const state = { fetched: 0, lastBody: body };
  pretender.get("/ad_plugin/house_creatives", () => {
    state.fetched++;
    return response(state.lastBody);
  });
  return state;
}

function creativesOf(owner) {
  return owner.lookup("service:site").get("house_creatives");
}

// The shared refetch jitters by up to 3s; zero it so `settled` can wait for it.
function noJitter(needs) {
  needs.hooks.beforeEach(() => sinon.stub(Math, "random").returns(0));
}

acceptance("house-creatives-config service", function (needs) {
  noJitter(needs);

  test("collapses concurrent signals into one request", async function (assert) {
    const tracker = creativesTracker();
    const service = this.owner.lookup("service:house-creatives-config");

    service.onSignal();
    service.onSignal();
    service.onSignal();
    await settled();

    assert.strictEqual(tracker.fetched, 1, "one request for three signals");
  });
});

acceptance("house-creatives-config service | member", function (needs) {
  noJitter(needs);
  needs.user();
  needs.settings({ no_ads_for_categories: "" });
  needs.site({
    house_creatives: {
      settings: {},
      creatives: {},
    },
  });

  test("refetches this viewer's creatives when the signal arrives", async function (assert) {
    updateCurrentUser({ staff: false, trust_level: 1, show_to_groups: true });
    const tracker = creativesTracker();

    await visit("/latest");

    await publishToMessageBus("/site/house-creatives/changed", {
      refresh: true,
    });
    await settled();

    assert.strictEqual(tracker.fetched, 1, "one refetch for the signal");
    assert.propEqual(
      creativesOf(this.owner),
      REFRESHED,
      "applies the refetched payload"
    );
  });
});

acceptance("house-creatives-config service | anonymous", function (needs) {
  noJitter(needs);
  needs.settings({ no_ads_for_categories: "" });
  needs.site({
    house_creatives: {
      settings: {},
      creatives: {},
    },
  });

  test("applies the pushed set without asking the endpoint", async function (assert) {
    const tracker = creativesTracker();

    await visit("/latest");

    await publishToMessageBus("/site/house-creatives/anonymous", REFRESHED);
    await settled();

    assert.strictEqual(
      tracker.fetched,
      0,
      "no HTTP refetch for a logged out viewer"
    );
    assert.propEqual(
      creativesOf(this.owner),
      REFRESHED,
      "applies the broadcast payload directly"
    );
  });
});
