import { click, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import TopicDraftsDropdown from "discourse/components/topic-drafts-dropdown";
import DMenus from "discourse/float-kit/components/d-menus";
import DiscourseURL from "discourse/lib/url";
import Composer from "discourse/models/composer";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | topic-drafts-dropdown", function (hooks) {
  setupRenderingTest(hooks);

  test("waits for a queued draft save when opening and resuming a draft from the menu", async function (assert) {
    this.currentUser.set("draft_count", 1);

    const composer = this.owner.lookup("service:composer");
    const saveRequests = [];
    const listRequests = [];
    const getRequests = [];
    let latestDraft = {
      action: Composer.CREATE_TOPIC,
      title: "Version A topic title",
      reply: "Version A reply with enough text to save",
      locale: "fr",
    };
    let latestSequence = 7;

    pretender.post(
      "/drafts.json",
      (request) => {
        saveRequests.push(request);
        const params = new URLSearchParams(request.requestBody);
        latestDraft = JSON.parse(params.get("data"));
        latestSequence = Number(params.get("sequence")) + 1;
        return response({ draft_sequence: latestSequence });
      },
      true
    );

    pretender.get("/drafts.json", (request) => {
      listRequests.push(request);
      return response({
        drafts: [
          {
            draft_key: Composer.NEW_TOPIC_KEY,
            sequence: latestSequence,
            data: JSON.stringify(latestDraft),
            created_at: "2026-01-01T00:00:00.000Z",
          },
        ],
      });
    });

    pretender.get(`/drafts/${Composer.NEW_TOPIC_KEY}.json`, (request) => {
      getRequests.push(request);
      return response({
        draft: JSON.stringify(latestDraft),
        draft_sequence: latestSequence,
      });
    });

    this.noop = () => {};

    await render(
      <template>
        <DMenus />
        <TopicDraftsDropdown
          @action={{this.noop}}
          @label="topic.create"
          @showDrafts={{true}}
        />
      </template>
    );

    composer.skipAutoSave = true;
    composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: Composer.NEW_TOPIC_KEY,
        draftSequence: 7,
        title: "Version A topic title",
        reply: "Version A reply with enough text to save",
        locale: "fr",
      })
    );

    composer.collapse();
    await waitUntil(() => saveRequests.length === 1);

    composer.model.setProperties({
      title: "Version B topic title",
      reply: "Version B reply with enough text to save",
    });
    composer.saveAndCloseComposer();

    const menuClickPromise = click("button.topic-drafts-menu-trigger");
    await Promise.resolve();

    assert.strictEqual(
      listRequests.length,
      0,
      "waits to fetch drafts list while queued save is pending"
    );

    pretender.resolve(saveRequests[0]);
    await waitUntil(() => saveRequests.length === 2);

    assert.strictEqual(
      listRequests.length,
      0,
      "still waits while the queued save request is in flight"
    );

    pretender.resolve(saveRequests[1]);
    await menuClickPromise;
    await waitUntil(() =>
      document.querySelector(".topic-drafts-menu-content .topic-drafts-item")
    );

    const reopenedSaveRequests = [];
    pretender.post("/drafts.json", (request) => {
      const params = new URLSearchParams(request.requestBody);
      reopenedSaveRequests.push(params);
      latestDraft = JSON.parse(params.get("data"));
      latestSequence = Number(params.get("sequence")) + 1;
      return response({ draft_sequence: latestSequence });
    });

    await click(
      ".topic-drafts-menu-content .topic-drafts-item:first-child button"
    );

    assert.strictEqual(
      getRequests.length,
      1,
      "fetches the latest draft via Draft.get when resuming from the menu"
    );
    assert.strictEqual(
      composer.model.reply,
      "Version B reply with enough text to save",
      "reopens the composer with the final queued edits"
    );
    assert.strictEqual(
      composer.model.locale,
      "fr",
      "preserves the draft's selected language when reopening from the menu"
    );
    assert.strictEqual(
      reopenedSaveRequests[0].get("sequence"),
      "9",
      "reopened composer starts from the sequence written by the queued save"
    );

    composer.model.set("reply", "Version C reply with enough text to save");
    composer.saveAndCloseComposer();
    await settled();

    const finalParams = reopenedSaveRequests.at(-1);
    assert.strictEqual(
      finalParams.get("sequence"),
      "10",
      "submits the next save with the updated draft sequence"
    );
    assert.strictEqual(
      JSON.parse(finalParams.get("data")).reply,
      "Version C reply with enough text to save",
      "persists subsequent edits after reopening from the menu"
    );
    assert.strictEqual(
      JSON.parse(finalParams.get("data")).locale,
      "fr",
      "persists the selected language on subsequent saves"
    );
  });

  test("does not reopen or recreate a draft when Draft.get returns null", async function (assert) {
    this.currentUser.set("draft_count", 1);

    const composer = this.owner.lookup("service:composer");
    const saveRequests = [];

    pretender.get("/drafts.json", () => {
      return response({
        drafts: [
          {
            draft_key: Composer.NEW_TOPIC_KEY,
            sequence: 8,
            data: JSON.stringify({
              action: Composer.CREATE_TOPIC,
              title: "Published elsewhere",
              reply: "Already published in another tab",
            }),
            created_at: "2026-01-01T00:00:00.000Z",
          },
        ],
      });
    });

    pretender.get(`/drafts/${Composer.NEW_TOPIC_KEY}.json`, () => {
      return response({
        draft: null,
        draft_sequence: 9,
      });
    });

    pretender.post("/drafts.json", (request) => {
      saveRequests.push(request);
      return response({ draft_sequence: 10 });
    });

    this.noop = () => {};

    await render(
      <template>
        <DMenus />
        <TopicDraftsDropdown
          @action={{this.noop}}
          @label="topic.create"
          @showDrafts={{true}}
        />
      </template>
    );

    await click("button.topic-drafts-menu-trigger");
    await waitUntil(() =>
      document.querySelector(".topic-drafts-menu-content .topic-drafts-item")
    );

    await click(
      ".topic-drafts-menu-content .topic-drafts-item:first-child button"
    );

    assert.strictEqual(
      composer.model,
      undefined,
      "does not reopen the composer for a deleted draft"
    );
    assert.strictEqual(
      saveRequests.length,
      0,
      "does not recreate the deleted draft"
    );
  });

  test("ignores a delayed Draft.get response if another composer opened while loading", async function (assert) {
    this.currentUser.set("draft_count", 1);

    const composer = this.owner.lookup("service:composer");
    const getRequests = [];

    pretender.get("/drafts.json", () => {
      return response({
        drafts: [
          {
            draft_key: Composer.NEW_TOPIC_KEY,
            sequence: 8,
            data: JSON.stringify({
              action: Composer.CREATE_TOPIC,
              title: "Stale draft title",
              reply: "Stale draft reply",
            }),
            created_at: "2026-01-01T00:00:00.000Z",
          },
        ],
      });
    });

    pretender.get(
      `/drafts/${Composer.NEW_TOPIC_KEY}.json`,
      (request) => {
        getRequests.push(request);
        return response({
          draft: JSON.stringify({
            action: Composer.CREATE_TOPIC,
            title: "Stale draft title",
            reply: "Stale draft reply",
          }),
          draft_sequence: 8,
        });
      },
      true
    );

    this.noop = () => {};

    await render(
      <template>
        <DMenus />
        <TopicDraftsDropdown
          @action={{this.noop}}
          @label="topic.create"
          @showDrafts={{true}}
        />
      </template>
    );

    await click("button.topic-drafts-menu-trigger");
    await waitUntil(() =>
      document.querySelector(".topic-drafts-menu-content .topic-drafts-item")
    );

    const resumeClickPromise = click(
      ".topic-drafts-menu-content .topic-drafts-item:first-child button"
    );
    await waitUntil(() => getRequests.length === 1);

    composer.skipAutoSave = true;
    composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "new_topic_2",
        draftSequence: 0,
        title: "Fresh topic title",
        reply: "",
      })
    );

    pretender.resolve(getRequests[0]);
    await resumeClickPromise;
    await settled();

    assert.strictEqual(
      composer.model.draftKey,
      "new_topic_2",
      "keeps the newly opened composer instead of replacing it with the delayed draft"
    );
    assert.strictEqual(
      composer.model.title,
      "Fresh topic title",
      "preserves the title typed into the newly opened composer"
    );

    const reusedModel = composer.model;
    const secondGetRequests = [];
    pretender.get(
      `/drafts/${Composer.NEW_TOPIC_KEY}.json`,
      (request) => {
        secondGetRequests.push(request);
        return response({
          draft: JSON.stringify({
            action: Composer.CREATE_TOPIC,
            title: "Stale draft title",
            reply: "Stale draft reply",
          }),
          draft_sequence: 8,
        });
      },
      true
    );

    await click("button.topic-drafts-menu-trigger");
    await waitUntil(() =>
      document.querySelector(".topic-drafts-menu-content .topic-drafts-item")
    );

    const reusedClickPromise = click(
      ".topic-drafts-menu-content .topic-drafts-item:first-child button"
    );
    await waitUntil(() => secondGetRequests.length === 1);

    reusedModel.setProperties({
      draftKey: "new_topic_3",
      title: "Reused model title",
    });

    pretender.resolve(secondGetRequests[0]);
    await reusedClickPromise;
    await settled();

    assert.strictEqual(
      composer.model.draftKey,
      "new_topic_3",
      "ignores a delayed response even when a reused composer model changed draftKey"
    );
    assert.strictEqual(
      composer.model.title,
      "Reused model title",
      "keeps the reused model's title intact"
    );

    composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "new_topic_clean_for_title",
        draftSequence: 0,
        title: "",
        reply: "",
      })
    );

    await click("button.topic-drafts-menu-trigger");
    await waitUntil(() =>
      document.querySelector(".topic-drafts-menu-content .topic-drafts-item")
    );

    const titleEditClickPromise = click(
      ".topic-drafts-menu-content .topic-drafts-item:first-child button"
    );
    await waitUntil(() => secondGetRequests.length === 2);

    composer.model.set("title", "Title typed during dropdown Draft.get");
    pretender.resolve(secondGetRequests[1]);
    await titleEditClickPromise;
    await settled();

    assert.strictEqual(
      composer.model.draftKey,
      "new_topic_clean_for_title",
      "ignores a delayed dropdown draft when the user typed a title into an existing clean composer"
    );
    assert.strictEqual(
      composer.model.title,
      "Title typed during dropdown Draft.get",
      "preserves the title typed into an existing clean composer during dropdown Draft.get"
    );
  });

  test("selecting a topic reply draft supersedes a pending new topic draft GET and suppresses stale errors", async function (assert) {
    this.currentUser.set("draft_count", 2);

    const composer = this.owner.lookup("service:composer");
    const getRequests = [];
    const routeStub = sinon.stub(DiscourseURL, "routeTo");
    const dialogAlertStub = sinon.stub(
      this.owner.lookup("service:dialog"),
      "alert"
    );

    pretender.get("/drafts.json", () => {
      return response({
        drafts: [
          {
            draft_key: Composer.NEW_TOPIC_KEY,
            sequence: 8,
            data: JSON.stringify({
              action: Composer.CREATE_TOPIC,
              title: "Pending new topic draft",
              reply: "Should be superseded",
            }),
            created_at: "2026-01-01T00:00:00.000Z",
          },
          {
            draft_key: "topic_42",
            sequence: 3,
            topic_id: 42,
            slug: "existing-topic",
            title: "Existing topic reply draft",
            data: JSON.stringify({
              action: Composer.REPLY,
              reply: "Existing reply draft",
            }),
            created_at: "2026-01-01T00:00:01.000Z",
          },
        ],
      });
    });

    pretender.get(
      `/drafts/${Composer.NEW_TOPIC_KEY}.json`,
      (request) => {
        getRequests.push(request);
        if (getRequests.length === 1) {
          return response({
            draft: JSON.stringify({
              action: Composer.CREATE_TOPIC,
              title: "Pending new topic draft",
              reply: "Should be superseded",
            }),
            draft_sequence: 8,
          });
        }
        return response(500, { errors: ["Internal Server Error"] });
      },
      true
    );

    this.noop = () => {};

    await render(
      <template>
        <DMenus />
        <TopicDraftsDropdown
          @action={{this.noop}}
          @label="topic.create"
          @showDrafts={{true}}
        />
      </template>
    );

    await click("button.topic-drafts-menu-trigger");
    await waitUntil(
      () =>
        document.querySelectorAll(
          ".topic-drafts-menu-content .topic-drafts-item"
        ).length === 2
    );

    document
      .querySelector(
        ".topic-drafts-menu-content .topic-drafts-item:first-child button"
      )
      .click();
    await waitUntil(() => getRequests.length === 1);

    document.querySelector("button.topic-drafts-menu-trigger").click();
    await waitUntil(
      () =>
        document.querySelectorAll(
          ".topic-drafts-menu-content .topic-drafts-item"
        ).length === 2
    );

    document
      .querySelector(
        ".topic-drafts-menu-content .topic-drafts-item:nth-child(2) button"
      )
      .click();
    await waitUntil(() => routeStub.calledOnce);

    assert.true(
      routeStub.calledOnceWith("/t/existing-topic/42"),
      "navigates to the selected topic reply draft"
    );

    pretender.resolve(getRequests[0]);
    await settled();

    assert.strictEqual(
      composer.model,
      undefined,
      "does not open the superseded new topic draft when its GET succeeds"
    );

    await click("button.topic-drafts-menu-trigger");
    await waitUntil(
      () =>
        document.querySelectorAll(
          ".topic-drafts-menu-content .topic-drafts-item"
        ).length === 2
    );

    document
      .querySelector(
        ".topic-drafts-menu-content .topic-drafts-item:first-child button"
      )
      .click();
    await waitUntil(() => getRequests.length === 2);

    document.querySelector("button.topic-drafts-menu-trigger").click();
    await waitUntil(
      () =>
        document.querySelectorAll(
          ".topic-drafts-menu-content .topic-drafts-item"
        ).length === 2
    );

    document
      .querySelector(
        ".topic-drafts-menu-content .topic-drafts-item:nth-child(2) button"
      )
      .click();
    await waitUntil(() => routeStub.calledTwice);

    pretender.resolve(getRequests[1]);
    await settled();

    assert.true(
      dialogAlertStub.notCalled,
      "does not show an error dialog when a superseded draft GET fails"
    );
  });
});
