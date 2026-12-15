import { destroy } from "@ember/destroyable";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  controlledEngine,
  extendSelects,
} from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import { handlePaste } from "discourse/ui-kit/select/-internals/coordinators/select-paste";

const A = { id: 1, name: "Apple" };
const B = { id: 2, name: "Banana" };
const C = { id: 3, name: "Cherry" };

/** A promise with its resolve and reject exposed, so a test controls when work settles. */
function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

/**
 * A multi-select engine searching "old", with spies for what a paste may clean up, and the scope
 * of the update each paste starts.
 */
function pasting({ engineArgs = {}, locked = false } = {}) {
  const setup = controlledEngine({
    options: [A, B, C],
    multiple: true,
    ...engineArgs,
  });
  const { engine } = setup;
  engine.setFilter("old");
  const scopes = [];
  const update = engine.update.bind(engine);
  engine.update = (work) =>
    update((scope) => {
      scopes.push(scope);
      return work(scope);
    });
  const suppressCount = sinon.spy();
  const clearQuery = sinon.spy(() => engine.setFilter(""));
  const paste = (parsePaste) => {
    const event = {
      clipboardData: { getData: () => "pasted" },
      preventDefault: sinon.spy(),
    };
    const done = handlePaste(event, {
      engine,
      parsePaste,
      locked,
      clearQuery,
      suppressCount,
    });
    return { event, done };
  };
  const values = () => setup.changes.map(([value]) => value);
  return { ...setup, scopes, suppressCount, clearQuery, paste, values };
}

/** Edits the search the way the query input does. */
function typeInto(engine, text) {
  engine.noteSearchEdit();
  engine.setFilter(text);
}

module("Unit | ui-kit | select | handlePaste", function (hooks) {
  setupTest(hooks);

  test("paste coordinator: an answer of any kind is added, then the search clears", async function (assert) {
    for (const [kind, answer] of [
      ["an array", () => ({ value: [A, B] })],
      ["a promise", () => deferred()],
      [
        "a then-able whose then returns nothing",
        () => {
          const gate = deferred();
          return {
            value: { then: (resolve) => void gate.promise.then(resolve) },
            resolve: gate.resolve,
          };
        },
      ],
    ]) {
      const setup = pasting();
      const { value, promise, resolve } = answer();
      const { event, done } = setup.paste(() => value ?? promise);

      assert.true(event.preventDefault.calledOnce, `${kind}: prevented`);
      assert.deepEqual(
        setup.values(),
        resolve ? [] : [[1, 2]],
        `${kind}: what is added at once`
      );
      assert.strictEqual(setup.engine.pending, !!resolve, `${kind}: pending`);
      resolve?.([A, B]);
      await done;

      assert.deepEqual(setup.values(), [[1, 2]], `${kind}: added once`);
      assert.true(setup.suppressCount.calledOnce, `${kind}: count suppressed`);
      assert.true(setup.clearQuery.calledOnce, `${kind}: search cleared`);
      assert.false(setup.engine.pending, `${kind}: no longer pending`);
    }
  });

  test("paste coordinator: a declined, empty, rejected, single or locked paste adds nothing", async function (assert) {
    for (const [name, answer, opts, calls, prevented] of [
      ["sync null", () => null, {}, 1, 0],
      ["promise of null", () => Promise.resolve(null), {}, 1, 1],
      ["empty list", () => [], {}, 1, 1],
      ["promise of an empty list", () => Promise.resolve([]), {}, 1, 1],
      ["rejection", () => Promise.reject(new Error("no")), {}, 1, 1],
      ["single", () => [A], { engineArgs: { multiple: false } }, 0, 0],
      ["locked", () => [A], { locked: true }, 0, 0],
    ]) {
      const setup = pasting(opts);
      const parser = sinon.spy(answer);
      const { event, done } = setup.paste(parser);
      await done;

      assert.strictEqual(parser.callCount, calls, `${name}: parser calls`);
      assert.strictEqual(
        event.preventDefault.callCount,
        prevented,
        `${name}: prevented`
      );
      assert.deepEqual(setup.values(), [], `${name}: nothing added`);
      assert.false(setup.clearQuery.called, `${name}: search kept`);
      assert.false(setup.suppressCount.called, `${name}: count kept`);
      assert.false(setup.engine.pending, `${name}: not pending`);
    }
  });

  test("paste coordinator: a clear made by change middleware wins over the paste's cleanup", async function (assert) {
    extendSelects((selects) =>
      selects.forAll((spec) =>
        spec.change((next, context) => {
          if (context.value.includes(2)) {
            context.control.clear();
          }
          next();
        })
      )
    );
    const setup = pasting({ engineArgs: { value: [1] } });
    const { event, done } = setup.paste(() => [B]);
    await done;

    assert.true(event.preventDefault.calledOnce, "prevented");
    assert.deepEqual(setup.values(), [[]], "only the clear lands");
    assert.true(setup.scopes[0].signal.aborted, "the clear superseded it");
    assert.strictEqual(setup.engine.filter, "old", "the search stays");
    assert.false(setup.clearQuery.called, "no cleanup ran");
  });

  test("paste coordinator: a search the user edits meanwhile is kept, other search changes are not edits", async function (assert) {
    for (const [name, change, edits, kept] of [
      ["typed", (e) => typeInto(e, "new"), 1, "new"],
      ["retyped", (e) => typeInto(e, "old"), 1, "old"],
      ["reloaded", (e) => e.reload(), 0, ""],
      ["cleared by the host", (e) => e.setFilter(""), 0, ""],
    ]) {
      const setup = pasting();
      const gate = deferred();
      const { done } = setup.paste(() => gate.promise);
      const before = setup.engine.searchEdits;
      try {
        change(setup.engine);
        assert.strictEqual(
          setup.engine.searchEdits - before,
          edits,
          `${name}: edits counted`
        );
        assert.false(setup.scopes[0].signal.aborted, `${name}: waiting`);
      } finally {
        gate.resolve([A]);
        await done;
      }

      assert.deepEqual(setup.values(), [[1]], `${name}: added`);
      assert.strictEqual(setup.engine.filter, kept, `${name}: search`);
      assert.strictEqual(
        setup.clearQuery.callCount,
        kept ? 0 : 1,
        `${name}: cleanup`
      );
      assert.strictEqual(
        setup.engine.searchEdits - before,
        edits,
        `${name}: the cleanup is no edit`
      );
    }
  });

  test("paste coordinator: an answer arriving after teardown reads nothing", async function (assert) {
    let gone = false;
    const loadContext = new Proxy(
      { tags: ["bug"] },
      {
        ownKeys(target) {
          if (gone) {
            throw new Error("the load context was read after teardown");
          }
          return Reflect.ownKeys(target);
        },
      }
    );
    const setup = pasting({ engineArgs: { loadContext } });
    const gate = deferred();
    const { done } = setup.paste(() => gate.promise);
    gone = true;
    destroy(setup.engine);
    gate.resolve([A]);
    await done;

    assert.deepEqual(setup.values(), [], "nothing is added");
  });

  test("paste coordinator: an answer is dropped when the load context differs when it arrives", async function (assert) {
    for (const minChars of [0, 2]) {
      for (const [name, change, lands] of [
        ["changed", (tags) => tags.push("new"), false],
        [
          "changed and restored",
          (tags, engine) => {
            tags.push("new");
            engine.reloadIfContextChanged();
            tags.pop();
          },
          true,
        ],
      ]) {
        const label = `${name}${minChars ? ", before any search" : ""}`;
        const tags = ["bug"];
        const setup = pasting({
          engineArgs: { minChars, loadContext: { tags } },
        });
        const gate = deferred();
        const { event, done } = setup.paste(() => gate.promise);

        try {
          change(tags, setup.engine);
          setup.engine.reloadIfContextChanged();
          assert.true(event.preventDefault.calledOnce, `${label}: prevented`);
          assert.false(setup.scopes[0].signal.aborted, `${label}: waiting`);
        } finally {
          gate.resolve([A]);
          await done;
        }

        assert.deepEqual(setup.values(), lands ? [[1]] : [], `${label}`);
        assert.strictEqual(
          setup.engine.filter,
          lands ? "" : "old",
          `${label}: search`
        );
      }
    }
  });
});
