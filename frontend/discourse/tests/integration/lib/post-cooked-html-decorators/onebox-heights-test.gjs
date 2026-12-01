import { find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import preserveOneboxHeights, {
  validateOneboxHeights,
} from "discourse/lib/post-cooked-html-decorators/onebox-heights";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function createCooked({
  boxSizing = "border-box",
  height = "120px",
  minHeight,
  source = "https://example.com/onebox",
  text = "Onebox preview",
} = {}) {
  const element = document.createElement("div");
  const onebox = document.createElement("aside");
  onebox.className = "onebox";
  onebox.dataset.oneboxSrc = source;
  onebox.textContent = text;
  Object.assign(onebox.style, {
    boxSizing,
    height,
    padding: "10px",
    border: "2px solid",
    margin: "0",
  });
  if (minHeight) {
    onebox.style.setProperty("min-height", minHeight, "important");
  }
  element.append(onebox);
  return { element, onebox };
}

module("Integration | Lib | onebox-heights", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(async function () {
    await render(
      <template>
        <div class="topic-post" style="width: 600px;"></div>
      </template>
    );
    this.container = find(".topic-post");
    this.decoratorState = new Map();
    this.cleanups = [];
    this.observers = [];
    this.frames = new Map();
    this.sandbox = sinon.createSandbox();

    const observers = this.observers;
    this.sandbox.stub(window, "ResizeObserver").callsFake(function (callback) {
      const observer = {
        notify: () => callback([]),
        observe: sinon.spy(),
        disconnect: sinon.spy(),
      };
      observers.push(observer);
      return observer;
    });

    let frameId = 0;
    this.requestFrame = this.sandbox
      .stub(window, "requestAnimationFrame")
      .callsFake((callback) => {
        this.frames.set(++frameId, callback);
        return frameId;
      });
    this.cancelFrame = this.sandbox
      .stub(window, "cancelAnimationFrame")
      .callsFake((id) => this.frames.delete(id));
    this.flushFrames = () => {
      const callbacks = [...this.frames.values()];
      this.frames.clear();
      callbacks.forEach((callback) => callback());
    };

    this.decorate = (element, options = {}) => {
      const cleanup = preserveOneboxHeights(element, {
        cooked: "original cooked",
        decoratorState: this.decoratorState,
        streamElement: true,
        ...options,
      });
      if (cleanup) {
        this.cleanups.push(cleanup);
      }
      return cleanup;
    };
    this.measure = (
      options,
      { container = this.container, decoratorState = this.decoratorState } = {}
    ) => {
      const { element } = createCooked(options);
      const cleanup = this.decorate(element, { decoratorState });
      container.append(element);
      this.observers.at(-1).notify();
      cleanup();
      element.remove();
    };
  });

  hooks.afterEach(function () {
    this.cleanups.forEach((cleanup) => cleanup());
    this.sandbox.restore();
  });

  test("restores the measured height before insertion and releases it after the first layout", function (assert) {
    this.measure();
    const { element, onebox } = createCooked({ height: "40px" });

    this.decorate(element);

    assert.false(element.isConnected, "decorates before insertion");
    assert.strictEqual(
      onebox.style.minHeight,
      "120px",
      "reserves the cached height"
    );

    this.container.append(element);
    assert.strictEqual(
      onebox.offsetHeight,
      120,
      "the first layout uses the reservation"
    );
    this.flushFrames();

    assert.strictEqual(onebox.style.minHeight, "", "releases the reservation");
    assert.strictEqual(onebox.offsetHeight, 40, "uses the new height");
  });

  test("restores detached content without reading live geometry or computed styles", function (assert) {
    this.measure();
    const { element, onebox } = createCooked({ height: "40px" });
    const geometry = this.sandbox.spy(
      Element.prototype,
      "getBoundingClientRect"
    );
    const computedStyle = this.sandbox.spy(window, "getComputedStyle");

    this.decorate(element);

    assert.false(element.isConnected, "restores before insertion");
    assert.strictEqual(
      onebox.style.minHeight,
      "120px",
      "restores cached height"
    );
    assert.false(geometry.called, "does not read live geometry");
    assert.false(computedStyle.called, "does not read computed styles");
  });

  for (const distinctRoots of [false, true]) {
    test(`batches restoration across ${distinctRoots ? "distinct" : "shared"} post roots`, function (assert) {
      const otherContainer = distinctRoots
        ? this.container.cloneNode(false)
        : this.container;
      if (distinctRoots) {
        this.container.append(otherContainer);
      }
      const otherState = new Map();
      this.measure();
      this.measure(
        { height: "180px" },
        {
          container: otherContainer,
          decoratorState: otherState,
        }
      );
      const first = createCooked({ height: "40px" });
      const second = createCooked({ height: "60px" });
      this.decorate(first.element);
      this.decorate(second.element, { decoratorState: otherState });
      this.container.append(first.element);
      otherContainer.append(second.element);
      const geometry = this.sandbox
        .stub(Element.prototype, "getBoundingClientRect")
        .callsFake(function () {
          assert.true(this.isConnected, "reads a connected cooked element");
          assert.true(
            [first.element, second.element].includes(this),
            "reads a queued cooked element"
          );
          assert.strictEqual(
            first.onebox.style.minHeight,
            "120px",
            "the first reservation remains during layout"
          );
          assert.strictEqual(
            second.onebox.style.minHeight,
            "180px",
            "the second reservation remains during layout"
          );
          return {};
        });

      assert.true(this.requestFrame.calledOnce, "requests one shared frame");
      assert.strictEqual(this.frames.size, 1, "queues one frame");
      this.flushFrames();

      assert.true(geometry.calledOnce, "forces layout only once");
      assert.strictEqual(
        first.onebox.style.minHeight,
        "",
        "releases the first minimum"
      );
      assert.strictEqual(
        second.onebox.style.minHeight,
        "",
        "releases the second minimum"
      );
    });
  }

  test("canceling one restoration preserves the other queued job", function (assert) {
    const otherState = new Map();
    this.measure();
    this.measure({}, { decoratorState: otherState });
    const first = createCooked({ minHeight: "25px" });
    const second = createCooked();
    const cleanup = this.decorate(first.element);
    this.decorate(second.element, { decoratorState: otherState });
    this.container.append(first.element, second.element);
    const firstGeometry = this.sandbox.spy(
      first.element,
      "getBoundingClientRect"
    );
    const secondGeometry = this.sandbox.spy(
      second.element,
      "getBoundingClientRect"
    );

    cleanup();

    assert.false(this.cancelFrame.called, "keeps the shared frame scheduled");
    assert.strictEqual(this.frames.size, 1, "leaves the other job queued");
    assert.strictEqual(
      first.onebox.style.minHeight,
      "25px",
      "restores canceled styles"
    );
    assert.strictEqual(
      second.onebox.style.minHeight,
      "120px",
      "keeps the remaining reservation"
    );
    this.flushFrames();

    assert.false(firstGeometry.called, "does not lay out the canceled job");
    assert.true(secondGeometry.calledOnce, "lays out the remaining job");
    assert.strictEqual(
      second.onebox.style.minHeight,
      "",
      "releases the remaining minimum"
    );
  });

  test("canceling the final queued restoration cancels the shared frame", function (assert) {
    const otherState = new Map();
    this.measure();
    this.measure({}, { decoratorState: otherState });
    const first = createCooked();
    const second = createCooked();
    const cleanupFirst = this.decorate(first.element);
    const cleanupSecond = this.decorate(second.element, {
      decoratorState: otherState,
    });
    const [frameId] = this.frames.keys();

    cleanupFirst();
    assert.false(
      this.cancelFrame.called,
      "does not cancel while another job remains"
    );
    cleanupSecond();

    assert.true(
      this.cancelFrame.calledOnceWithExactly(frameId),
      "cancels the shared frame once"
    );
    assert.strictEqual(this.frames.size, 0, "leaves no pending frame");
    assert.strictEqual(
      first.onebox.style.minHeight,
      "",
      "releases the first minimum"
    );
    assert.strictEqual(
      second.onebox.style.minHeight,
      "",
      "releases the final minimum"
    );
  });

  test("releases disconnected restoration styles without forcing layout", function (assert) {
    this.measure();
    const { element, onebox } = createCooked({ minHeight: "25px" });
    const cleanup = this.decorate(element);
    this.container.append(element);
    element.remove();
    const geometry = this.sandbox.spy(
      Element.prototype,
      "getBoundingClientRect"
    );

    this.flushFrames();
    cleanup();

    assert.false(geometry.called, "does not lay out disconnected content");
    assert.strictEqual(
      onebox.style.minHeight,
      "25px",
      "restores the authored minimum"
    );
    assert.strictEqual(
      onebox.style.getPropertyPriority("min-height"),
      "important",
      "restores the authored priority"
    );
    assert.strictEqual(this.frames.size, 0, "leaves no pending frame");
    assert.false(
      this.cancelFrame.called,
      "cleanup does not cancel an already flushed frame"
    );
  });

  for (const boxSizing of ["content-box", "border-box"]) {
    test(`reserves the computed CSS height for ${boxSizing} oneboxes`, function (assert) {
      this.measure({ boxSizing });
      const { element, onebox } = createCooked({ boxSizing, height: "40px" });

      this.decorate(element);
      this.container.append(element);

      assert.strictEqual(
        onebox.style.minHeight,
        "120px",
        "reserves CSS height"
      );
      assert.strictEqual(
        onebox.offsetHeight,
        boxSizing === "content-box" ? 144 : 120,
        "does not double-count borders"
      );
    });
  }

  test("restores an authored inline minimum and its priority after layout", function (assert) {
    this.measure();
    const { element, onebox } = createCooked({ minHeight: "25px" });
    this.decorate(element);
    this.container.append(element);

    this.flushFrames();

    assert.strictEqual(
      onebox.style.minHeight,
      "25px",
      "restores authored min-height"
    );
    assert.strictEqual(
      onebox.style.getPropertyPriority("min-height"),
      "important",
      "restores authored priority"
    );
  });

  for (const changed of ["cooked", "text", "source"]) {
    test(`does not reuse a measurement when ${changed} changes`, function (assert) {
      this.measure();
      const { element, onebox } = createCooked(
        changed === "cooked" ? {} : { [changed]: "changed" }
      );

      this.decorate(
        element,
        changed === "cooked" ? { cooked: "changed cooked" } : {}
      );

      assert.strictEqual(onebox.style.minHeight, "", "skips stale height");
      assert.strictEqual(this.frames.size, 0, "no release is scheduled");
    });
  }

  test("does not reuse measurements after the stable post container changes width", function (assert) {
    this.measure();
    this.container.style.width = "400px";
    validateOneboxHeights(this.container);
    const { element, onebox } = createCooked();

    this.decorate(element);

    assert.strictEqual(
      onebox.style.minHeight,
      "",
      "skips stale container width"
    );
  });

  for (const changed of ["width", "fontSize"]) {
    test(`validates every cache for the changed root's ${changed} without invalidating another root`, function (assert) {
      const sameRootState = new Map();
      const otherRootState = new Map();
      const otherContainer = this.container.cloneNode(false);
      this.container.append(otherContainer);
      this.measure();
      this.measure({}, { decoratorState: sameRootState });
      this.measure(
        {},
        {
          container: otherContainer,
          decoratorState: otherRootState,
        }
      );
      this.container.style[changed] = changed === "width" ? "400px" : "32px";
      otherContainer.style[changed] = changed === "width" ? "400px" : "32px";

      validateOneboxHeights(this.container);

      const first = createCooked();
      const sameRoot = createCooked();
      const otherRoot = createCooked();
      this.decorate(first.element);
      this.decorate(sameRoot.element, { decoratorState: sameRootState });
      this.decorate(otherRoot.element, { decoratorState: otherRootState });
      assert.strictEqual(
        first.onebox.style.minHeight,
        "",
        "invalidates the first cache for the validated root"
      );
      assert.strictEqual(
        sameRoot.onebox.style.minHeight,
        "",
        "invalidates the other cache for the validated root"
      );
      assert.strictEqual(
        otherRoot.onebox.style.minHeight,
        "120px",
        "does not validate another root implicitly"
      );
    });
  }

  test("validation preserves cached heights when the root has not changed", function (assert) {
    this.measure();

    validateOneboxHeights(this.container);

    const { element, onebox } = createCooked();
    this.decorate(element);
    assert.strictEqual(
      onebox.style.minHeight,
      "120px",
      "retains a valid measurement"
    );
  });

  test("remeasures live oneboxes when their size changes", function (assert) {
    const { element, onebox } = createCooked();
    const cleanup = this.decorate(element);
    const observer = this.observers.at(-1);
    observer.notify();
    assert.strictEqual(this.decoratorState.size, 0, "ignores detached content");
    this.container.append(element);
    observer.notify();
    onebox.style.height = "180px";
    observer.notify();
    cleanup();
    element.remove();

    const replacement = createCooked();
    this.decorate(replacement.element);

    assert.strictEqual(
      replacement.onebox.style.minHeight,
      "180px",
      "uses the resized height"
    );
  });

  test("teardown disconnects observation, cancels release, and restores authored styles", function (assert) {
    this.measure();
    const { element, onebox } = createCooked({ minHeight: "25px" });
    const cleanup = this.decorate(element);
    const observer = this.observers.at(-1);
    this.container.append(element);
    const [frameId] = this.frames.keys();

    cleanup();

    assert.true(observer.disconnect.calledOnce, "disconnects the observer");
    assert.true(this.cancelFrame.calledWith(frameId), "cancels the frame");
    assert.strictEqual(this.frames.size, 0, "leaves no pending release");
    assert.strictEqual(
      onebox.style.minHeight,
      "25px",
      "restores authored min-height without waiting for layout"
    );
    assert.strictEqual(
      onebox.style.getPropertyPriority("min-height"),
      "important",
      "restores authored priority"
    );
    observer.notify();
    assert.strictEqual(this.decoratorState.size, 0, "ignores late callbacks");
  });

  test("keeps visible measurements when another onebox is hidden and unmeasurable", function (assert) {
    const visible = createCooked();
    const hidden = createCooked({ height: "auto" });
    hidden.onebox.style.display = "none";
    visible.element.append(hidden.onebox);
    const cleanup = this.decorate(visible.element);
    this.container.append(visible.element);
    this.observers.at(-1).notify();
    cleanup();
    visible.element.remove();

    const replacement = createCooked();
    const second = createCooked();
    replacement.element.append(second.onebox);
    this.decorate(replacement.element);

    assert.strictEqual(
      replacement.onebox.style.minHeight,
      "120px",
      "reserves the visible height"
    );
    assert.strictEqual(
      second.onebox.style.minHeight,
      "",
      "skips the hidden height"
    );
  });

  test("does not reuse measurements after the container font changes", function (assert) {
    this.measure();
    this.container.style.fontSize = "32px";
    validateOneboxHeights(this.container);
    const { element, onebox } = createCooked();
    this.decorate(element);

    assert.strictEqual(onebox.style.minHeight, "", "skips stale font");
  });

  test("release preserves an external important minimum even when its value matches the reservation", function (assert) {
    this.measure();
    const { element, onebox } = createCooked();
    this.decorate(element);
    this.container.append(element);
    onebox.style.setProperty("min-height", "120px", "important");
    this.flushFrames();

    assert.strictEqual(
      onebox.style.getPropertyPriority("min-height"),
      "important",
      "keeps external priority"
    );
  });

  test("does not observe or reserve heights outside the stream", function (assert) {
    this.measure();
    const count = this.observers.length;
    const { element, onebox } = createCooked();

    const cleanup = this.decorate(element, { streamElement: false });

    assert.strictEqual(cleanup, undefined, "no stream lifecycle");
    assert.strictEqual(this.observers.length, count, "no observer");
    assert.strictEqual(onebox.style.minHeight, "", "no reservation");
    assert.strictEqual(this.frames.size, 0, "no layout callback");
  });
});
