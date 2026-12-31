import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { MAX_TIMINGS } from "discourse/services/screen-track";
import pretender, {
  middlewareRateLimit,
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";

module("Unit | Service | screen-track", function (hooks) {
  setupTest(hooks);

  test("consolidateTimings", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    tracker.consolidateTimings({ 1: 10, 2: 5 }, 10, 1);
    tracker.consolidateTimings({ 1: 5, 3: 1 }, 3, 1);
    const consolidated = tracker.consolidateTimings({ 1: 5, 3: 1, 4: 5 }, 3, 2);

    assert.deepEqual(
      consolidated,
      [
        { timings: { 1: 15, 2: 5, 3: 1 }, topicTime: 13, topicId: 1 },
        { timings: { 1: 5, 3: 1, 4: 5 }, topicTime: 3, topicId: 2 },
      ],
      "expecting consolidated timings to match correctly"
    );

    await tracker.sendNextConsolidatedTiming();

    assert.strictEqual(
      tracker.highestReadFromCache(2),
      4,
      "caches highest read post number for second topic"
    );
  });

  test("keeps re-queuing timings once the failure delays are exhausted", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");
    pretender.post("/topics/timings", () => response(500, {}));

    tracker.consolidateTimings({ 1: 10 }, 10, 1);

    for (let attempt = 0; attempt < 6; attempt++) {
      tracker._blockSendingToServerTill = null;
      await tracker.sendNextConsolidatedTiming();
    }

    assert.deepEqual(
      tracker._consolidatedTimings,
      [{ timings: { 1: 10 }, topicTime: 10, topicId: 1 }],
      "the read timings are never dropped"
    );
  });

  test("preserves all queued topics when consolidating three or more topics", function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    tracker.consolidateTimings({ 1: 10 }, 10, 1);
    tracker.consolidateTimings({ 1: 10 }, 10, 2);
    tracker.consolidateTimings({ 1: 10 }, 10, 3);
    tracker.consolidateTimings({ 2: 5 }, 5, 1);

    assert.deepEqual(
      tracker._consolidatedTimings.map((entry) => entry.topicId),
      [3, 2, 1],
      "no queued topic is overwritten when moving an earlier topic to the end"
    );
  });

  test("sends consolidated timings in bounded batches", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    const requests = [];
    pretender.post("/topics/timings", (request) => {
      requests.push(parsePostData(request.requestBody));
      return response(200, {});
    });

    const readPosts = [];
    tracker._topicController = {
      get: () => undefined,
      readPosts: (topicId, postNumbers) => readPosts.push(postNumbers),
    };

    const totalPostNumbers = MAX_TIMINGS + 25;
    const timings = {};
    for (let postNumber = 1; postNumber <= totalPostNumbers; postNumber++) {
      timings[postNumber] = 10;
    }
    tracker.consolidateTimings(timings, 42, 1);

    await tracker.sendNextConsolidatedTiming();

    assert.strictEqual(requests.length, 1, "sends one request at a time");
    assert.strictEqual(
      Object.keys(requests[0].timings).length,
      MAX_TIMINGS,
      "caps the request at the server-side bound"
    );
    assert.deepEqual(
      readPosts[0],
      Array.from({ length: MAX_TIMINGS }, (_, index) => index + 1),
      "only acknowledges the posts that were sent"
    );
    assert.strictEqual(
      tracker.highestReadFromCache(1),
      totalPostNumbers,
      "keeps the highest read cache until the final batch succeeds"
    );

    await tracker.sendNextConsolidatedTiming();

    assert.strictEqual(
      requests.length,
      2,
      "sends the remainder on the next pass"
    );
    const remainingBatch = requests[1] || { timings: {} };
    assert.deepEqual(
      Object.keys(remainingBatch.timings).map((key) => parseInt(key, 10)),
      Array.from({ length: 25 }, (_, index) => MAX_TIMINGS + index + 1),
      "the remainder is not dropped"
    );
    assert.deepEqual(
      readPosts.flat(),
      Array.from({ length: totalPostNumbers }, (_, index) => index + 1),
      "every post is eventually acknowledged"
    );
    assert.deepEqual(
      tracker._consolidatedTimings,
      [],
      "nothing is left queued"
    );
    assert.strictEqual(
      tracker.highestReadFromCache(1),
      undefined,
      "clears the highest read cache once every post is sent"
    );
    assert.deepEqual(
      requests.map((request) => parseInt(request.topic_time, 10)),
      [42, 0],
      "topic time is only sent once"
    );
  });

  test("retries a failed bounded batch without losing remaining timings or duplicating topic time", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    const accepted = [];
    let attempts = 0;
    pretender.post("/topics/timings", (request) => {
      attempts++;
      if (attempts === 1) {
        return response(500, {});
      }
      accepted.push(parsePostData(request.requestBody));
      return response(200, {});
    });

    const readPosts = [];
    tracker._topicController = {
      get: () => undefined,
      readPosts: (topicId, postNumbers) => readPosts.push(postNumbers),
    };

    const totalPostNumbers = MAX_TIMINGS + 25;
    const timings = {};
    for (let postNumber = 1; postNumber <= totalPostNumbers; postNumber++) {
      timings[postNumber] = 10;
    }
    tracker.consolidateTimings(timings, 42, 1);

    await tracker.sendNextConsolidatedTiming();

    assert.strictEqual(
      readPosts.length,
      0,
      "a failed batch acknowledges nothing"
    );
    assert.strictEqual(
      tracker._consolidatedTimings.length,
      1,
      "the failed batch and remainder stay consolidated"
    );

    for (let attempt = 0; attempt < 2; attempt++) {
      tracker._blockSendingToServerTill = null;
      await tracker.sendNextConsolidatedTiming();
    }

    assert.strictEqual(accepted.length, 2, "the retry sends bounded batches");
    assert.deepEqual(
      readPosts.flat(),
      Array.from({ length: totalPostNumbers }, (_, index) => index + 1),
      "every post is eventually acknowledged"
    );
    assert.deepEqual(tracker._consolidatedTimings, [], "nothing is dropped");
    assert.strictEqual(
      accepted.reduce((sum, data) => sum + parseInt(data.topic_time, 10), 0),
      42,
      "the retry does not duplicate topic time"
    );
  });

  test("drops remaining timings when a batch fails with a non-retryable error", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    let requests = 0;
    pretender.post("/topics/timings", () => {
      requests++;
      return response(404, {});
    });

    const timings = {};
    for (let postNumber = 1; postNumber <= MAX_TIMINGS + 25; postNumber++) {
      timings[postNumber] = 10;
    }
    tracker.consolidateTimings(timings, 42, 1);

    await tracker.sendNextConsolidatedTiming();

    assert.strictEqual(requests, 1, "only attempts the first batch");
    assert.deepEqual(
      tracker._consolidatedTimings,
      [],
      "does not re-queue remaining timings for an inaccessible topic"
    );
  });

  test("keeps draining a backlog after the reader leaves the topic", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    const requests = [];
    let firstRequestReceived;
    const firstRequestReceivedGate = new Promise(
      (resolve) => (firstRequestReceived = resolve)
    );
    let releaseFirstRequest;
    const firstRequestGate = new Promise(
      (resolve) => (releaseFirstRequest = resolve)
    );

    pretender.post("/topics/timings", async (request) => {
      requests.push(parsePostData(request.requestBody));
      if (requests.length === 1) {
        firstRequestReceived();
        await firstRequestGate;
      }
      return response(200, {});
    });

    tracker.start(1, { get: () => undefined, readPosts: () => {} });

    const timings = {};
    for (let postNumber = 1; postNumber <= MAX_TIMINGS * 2; postNumber++) {
      timings[postNumber] = 10;
    }
    tracker.consolidateTimings(timings, 42, 1);

    const inFlight = tracker.sendNextConsolidatedTiming();
    await firstRequestReceivedGate;

    tracker.consolidateTimings({ 1: 5 }, 5, 2);
    tracker.stop();
    await new Promise((resolve) => setTimeout(resolve, 20));

    assert.strictEqual(
      requests.length,
      1,
      "stopping does not overlap a second request while the first is in flight"
    );

    releaseFirstRequest();
    await inFlight;

    for (let attempt = 0; attempt < 50 && requests.length < 3; attempt++) {
      await new Promise((resolve) => setTimeout(resolve, 10));
    }

    assert.strictEqual(
      requests.length,
      3,
      "the remaining batches are sent without the tracking interval"
    );
    const topic1Requests = requests.filter(
      (request) => parseInt(request.topic_id, 10) === 1
    );
    assert.strictEqual(
      topic1Requests.length,
      2,
      "both batches for the original topic are sent"
    );
    assert.deepEqual(
      Object.keys(topic1Requests[1]?.timings ?? {}).map((key) =>
        parseInt(key, 10)
      ),
      Array.from(
        { length: MAX_TIMINGS },
        (_, index) => MAX_TIMINGS + index + 1
      ),
      "the whole backlog is eventually sent"
    );
    assert.strictEqual(
      parseInt(topic1Requests[1]?.topic_time, 10),
      0,
      "topic time is not sent twice"
    );
  });

  test("drains a queued backlog when tracking stops", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    const requests = [];
    pretender.post("/topics/timings", (request) => {
      requests.push(parsePostData(request.requestBody));
      return response(200, {});
    });

    tracker.start(1, { get: () => undefined, readPosts: () => {} });
    tracker._lastScrolled = Date.now() - 1000 * 60 * 60;
    tracker.consolidateTimings(
      Object.fromEntries(
        Array.from({ length: MAX_TIMINGS * 2 }, (_, index) => [index + 1, 10])
      ),
      42,
      1
    );

    tracker.stop();

    for (let attempt = 0; attempt < 50 && requests.length < 2; attempt++) {
      await new Promise((resolve) => setTimeout(resolve, 10));
    }

    assert.strictEqual(
      requests.length,
      2,
      "the backlog queued before stopping is still sent"
    );
    assert.deepEqual(
      Object.keys(requests[1]?.timings ?? {}).map((key) => parseInt(key, 10)),
      Array.from(
        { length: MAX_TIMINGS },
        (_, index) => MAX_TIMINGS + index + 1
      ),
      "the whole backlog is sent"
    );
    assert.deepEqual(
      tracker._consolidatedTimings,
      [],
      "nothing is left queued"
    );
  });

  test("waits the advertised Retry-After before sending timings again", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");
    pretender.post("/topics/timings", () => middlewareRateLimit(60));

    tracker.consolidateTimings({ 1: 10 }, 10, 1);
    const before = Date.now();
    await tracker.sendNextConsolidatedTiming();

    assert.true(
      tracker._blockSendingToServerTill - before >= 60000,
      "the server's Retry-After beats the local backoff ladder"
    );
  });

  test("does not track a deleted topic", function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    tracker.start(1, {
      get() {
        return { deleted: true };
      },
    });

    assert.strictEqual(
      tracker._topicId,
      undefined,
      "deleted topic tracking is not started"
    );
  });

  test("does not track a post in a deleted topic", function (assert) {
    const tracker = this.owner.lookup("service:screen-track");

    tracker.start(1, {
      get(property) {
        return property === "topic.deleted" ? true : undefined;
      },
    });

    assert.strictEqual(
      tracker._topicId,
      undefined,
      "post tracking in a deleted topic is not started"
    );
  });

  test("stops tracking when entering a deleted topic", function (assert) {
    const tracker = this.owner.lookup("service:screen-track");
    const liveTopicController = {
      get() {
        return undefined;
      },
    };

    tracker.start(1, liveTopicController);
    tracker.start(2, {
      get(property) {
        return property === "model.deleted";
      },
    });

    assert.strictEqual(tracker._topicId, null, "tracking is stopped");
    assert.strictEqual(tracker._interval, null, "tracking interval is cleared");
  });

  test("appEvent topic:timings-sent is triggered after posting consolidated timings", async function (assert) {
    const tracker = this.owner.lookup("service:screen-track");
    const appEvents = this.owner.lookup("service:app-events");

    appEvents.on("topic:timings-sent", () => {
      assert.step("sent");
    });

    tracker.consolidateTimings({ 1: 10, 2: 5 }, 10, 1);
    await tracker.sendNextConsolidatedTiming();

    await assert.verifySteps(["sent"]);
  });
});
