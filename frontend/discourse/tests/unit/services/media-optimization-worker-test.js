import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

function imageFile(id, overrides = {}) {
  const type = overrides.type ?? "image/jpeg";
  return {
    id,
    name: `${id}.jpg`,
    type,
    size: 1024,
    // Blob#arrayBuffer settles in real time, outside the fake clock
    data: { type, arrayBuffer: async () => new ArrayBuffer(8) },
    ...overrides,
  };
}

module("Unit | Service | media-optimization-worker", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.clock = sinon.useFakeTimers({
      toFake: ["setTimeout", "clearTimeout"],
    });

    this.owner.lookup(
      "service:site-settings"
    ).composer_media_optimization_image_bytes_optimization_threshold = 0;

    this.service = this.owner.lookup("service:media-optimization-worker");
    this.workers = [];
    sinon.stub(window, "Worker").callsFake(() => {
      const worker = { postMessage: sinon.stub(), terminate: sinon.stub() };
      this.workers.push(worker);
      return worker;
    });

    this.optimize = (id) => {
      const state = { settled: false, result: undefined };
      this.service.optimizeImage(imageFile(id)).then((file) => {
        state.settled = true;
        state.result = file;
      });
      return state;
    };
  });

  hooks.afterEach(function () {
    this.service.stopWorker();
    this.clock.restore();
    sinon.restore();
  });

  test("cancelling the only pending file replaces the worker", async function (assert) {
    const stuck = this.optimize("stuck");
    await this.clock.tickAsync(0);

    this.service.cancel("stuck");
    await this.clock.tickAsync(0);
    assert.true(stuck.settled, "the cancelled file settles");
    assert.true(
      this.workers[0].terminate.calledOnce,
      "the worker it may be stuck in is terminated"
    );

    this.optimize("retry");
    await this.clock.tickAsync(0);
    assert.strictEqual(this.workers.length, 2, "a retry gets a fresh worker");
  });

  test("cancelling one of several pending files keeps the worker", async function (assert) {
    const first = this.optimize("first");
    const second = this.optimize("second");
    await this.clock.tickAsync(0);

    this.service.cancel("first");
    await this.clock.tickAsync(0);
    assert.true(first.settled, "the cancelled file settles");
    assert.false(second.settled, "the other file is still being optimized");
    assert.false(this.workers[0].terminate.called, "the worker is kept");
  });

  test("cancelling the remaining file after a late reply allows a fresh retry", async function (assert) {
    this.optimize("cancelled");
    const remaining = this.optimize("remaining");
    await this.clock.tickAsync(0);

    this.service.cancel("cancelled");
    this.workers[0].onmessage({
      data: { type: "skipped", fileId: "cancelled", fileName: "cancelled.jpg" },
    });
    await this.clock.tickAsync(0);

    assert.false(remaining.settled, "the other file is still pending");
    assert.strictEqual(
      this.service.workerPendingCount,
      1,
      "the cancelled file's reply does not decrement the pending count again"
    );
    assert.false(this.workers[0].terminate.called, "the shared worker is kept");

    this.service.cancel("remaining");
    await this.clock.tickAsync(0);
    assert.true(remaining.settled, "the remaining file can be cancelled");
    assert.true(
      this.workers[0].terminate.calledOnce,
      "cancelling the last file terminates the worker"
    );

    const retry = this.optimize("remaining");
    await this.clock.tickAsync(0);
    assert.strictEqual(this.workers.length, 2, "the retry gets a fresh worker");
    this.workers[1].onmessage({
      data: { type: "skipped", fileId: "remaining", fileName: "remaining.jpg" },
    });
    await this.clock.tickAsync(0);
    assert.true(retry.settled, "the retry completes normally");
  });

  test("a read failure after cancellation does not prevent cancelling the next upload", async function (assert) {
    let rejectRead;
    const file = imageFile("cancelled");
    file.data.arrayBuffer = () =>
      new Promise((resolve, reject) => (rejectRead = reject));
    this.service.optimizeImage(file);

    this.service.cancel(file.id);
    await this.clock.tickAsync(0);
    rejectRead(new Error("Read failed"));
    await this.clock.tickAsync(0);

    const next = this.optimize("next");
    await this.clock.tickAsync(0);
    assert.strictEqual(
      this.service.workerPendingCount,
      1,
      "the late read failure does not affect the next upload's pending count"
    );
    this.service.cancel("next");
    await this.clock.tickAsync(0);

    assert.true(next.settled, "the next upload can be cancelled");
    assert.true(
      this.workers[1].terminate.calledOnce,
      "the unresponsive replacement worker is terminated"
    );
  });

  test("a read failure from a stopped worker does not settle a retry of the same file", async function (assert) {
    let rejectRead;
    const file = imageFile("retry");
    file.data.arrayBuffer = () =>
      new Promise((resolve, reject) => (rejectRead = reject));
    this.service.optimizeImage(file);

    this.service.stopWorker();
    await this.clock.tickAsync(0);
    const retry = this.optimize(file.id);
    await this.clock.tickAsync(0);
    rejectRead(new Error("Read failed"));
    await this.clock.tickAsync(0);

    assert.false(retry.settled, "the retry keeps waiting for its own result");

    this.workers[1].onmessage({
      data: { type: "skipped", fileId: file.id, fileName: file.name },
    });
    await this.clock.tickAsync(0);
    assert.true(retry.settled, "the retry completes with its own result");
  });

  test("closing the composer settles in-flight optimizations", async function (assert) {
    const pending = this.optimize("pending");
    await this.clock.tickAsync(0);

    this.owner.lookup("service:app-events").trigger("composer:closed");
    await this.clock.tickAsync(0);
    assert.true(pending.settled, "the upload is not left hanging");
  });

  test("converts JXL and HEIC files by default", async function (assert) {
    this.service.optimizeImage(
      imageFile("photo-jxl", { name: "photo.jxl", type: "image/jxl" })
    );
    this.service.optimizeImage(
      imageFile("photo-heic", { name: "photo.heic", type: "image/heic" })
    );
    await this.clock.tickAsync(0);

    assert.strictEqual(
      this.workers[0].postMessage.callCount,
      2,
      "posts both files to the worker"
    );
    assert.strictEqual(
      this.workers[0].postMessage.firstCall.args[0].type,
      "convert",
      "sends JXL files for conversion"
    );
    assert.strictEqual(
      this.workers[0].postMessage.firstCall.args[0].fileId,
      "photo-jxl",
      "preserves the JXL fileId"
    );
    assert.strictEqual(
      this.workers[0].postMessage.secondCall.args[0].type,
      "convert",
      "sends HEIC files for conversion"
    );
    assert.strictEqual(
      this.workers[0].postMessage.secondCall.args[0].fileId,
      "photo-heic",
      "preserves the HEIC fileId"
    );
  });

  test("converts GIF files at or above the threshold and skips smaller ones", async function (assert) {
    this.owner.lookup(
      "service:site-settings"
    ).composer_media_optimization_gif_conversion_threshold = 1000;

    await this.service.optimizeImage(
      imageFile("small-gif", {
        name: "small.gif",
        type: "image/gif",
        size: 500,
      })
    );
    assert.strictEqual(
      this.workers.length,
      0,
      "skips GIFs smaller than the threshold without starting a worker"
    );

    this.service.optimizeImage(
      imageFile("large-gif", {
        name: "large.gif",
        type: "image/gif",
        size: 1000,
      })
    );
    await this.clock.tickAsync(0);

    assert.strictEqual(
      this.workers.length,
      1,
      "starts a worker for GIFs meeting the threshold"
    );
    assert.true(
      this.workers[0].postMessage.calledOnce,
      "posts the large GIF to the worker"
    );
    assert.strictEqual(
      this.workers[0].postMessage.firstCall.args[0].type,
      "convertAnimated",
      "sends the large GIF as convertAnimated"
    );
    assert.strictEqual(
      this.workers[0].postMessage.firstCall.args[0].fileId,
      "large-gif",
      "preserves the GIF fileId"
    );
  });

  test("terminates an idle worker and clears upload data after file completion", async function (assert) {
    const job = this.optimize("photo");
    await this.clock.tickAsync(0);
    assert.notStrictEqual(
      this.service.currentComposerUploadData,
      null,
      "retains upload data while the job is pending"
    );

    this.workers[0].onmessage({
      data: {
        type: "file",
        fileId: "photo",
        fileName: "photo.jpg",
        outputType: "image/jpeg",
        file: new ArrayBuffer(4),
      },
    });
    await this.clock.tickAsync(0);

    assert.true(job.settled, "settles the completed upload");
    assert.strictEqual(
      this.service.currentComposerUploadData,
      null,
      "clears upload data once no jobs remain pending"
    );
    assert.false(
      this.workers[0].terminate.called,
      "keeps the worker warm before the idle timeout expires"
    );

    await this.clock.tickAsync(29_999);
    assert.false(
      this.workers[0].terminate.called,
      "does not terminate before 30 seconds of idleness"
    );

    await this.clock.tickAsync(1);
    assert.true(
      this.workers[0].terminate.calledOnce,
      "terminates the worker after 30 seconds of idleness"
    );
  });

  test("a new upload cancels the pending idle termination timer", async function (assert) {
    this.optimize("first");
    await this.clock.tickAsync(0);
    this.workers[0].onmessage({
      data: { type: "skipped", fileId: "first", fileName: "first.jpg" },
    });
    await this.clock.tickAsync(20_000);

    const second = this.optimize("second");
    await this.clock.tickAsync(15_000);

    assert.false(
      this.workers[0].terminate.called,
      "keeps the worker alive past the first idle deadline while a new upload runs"
    );
    assert.strictEqual(
      this.workers.length,
      1,
      "reuses the existing worker for the second upload"
    );

    this.workers[0].onmessage({
      data: { type: "skipped", fileId: "second", fileName: "second.jpg" },
    });
    await this.clock.tickAsync(0);
    assert.true(second.settled, "settles the second upload");

    await this.clock.tickAsync(30_000);
    assert.true(
      this.workers[0].terminate.calledOnce,
      "terminates 30 seconds after the second upload finishes"
    );
  });
});
