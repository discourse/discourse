import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import DMenus from "discourse/float-kit/components/d-menus";
import KeyValueStore from "discourse/lib/key-value-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import SuggestedEditsReviewModal from "discourse/plugins/discourse-suggested-edits/discourse/components/modal/suggested-edits-review";

const CREATED_AT = "2026-11-12T10:00:00.000Z";
const VIEW_MODE_KEY = "suggested-edits-view-mode";
const viewModeStore = new KeyValueStore("discourse_suggested_edits_");

const ACCEPT = ".suggested-edit-stepper__accept";
const REJECT = ".suggested-edit-stepper__reject";
const EDIT = ".suggested-edit-stepper__edit";
const UNDO = ".suggested-edit-stepper__undo";
const TITLE = ".suggested-edit-stepper__title";
const DETAIL = ".suggested-edit-stepper__detail";
const COMPLETE = ".suggested-edit-stepper.--complete";
const CONTENT = ".suggested-edit-full-post__content";
const SAVE_EDIT = ".suggested-edit-item-editor__save";
const CANCEL_EDIT = ".suggested-edit-item-editor__cancel";
const APPLY = ".suggested-edits-review-footer__apply";
const ACCEPT_ALL = ".suggested-edits-review-footer__accept-all";
const REMAINING = ".suggested-edits-review-footer__remaining";
const DIALOG_SAFE = ".dialog-footer .btn:first-child";
const DIALOG_CONFIRM = ".dialog-footer .btn:last-child";

function buildChange(id, position, before, after, context = {}) {
  return {
    id,
    position,
    before_text: before,
    after_text: after,
    diff_html: `<div class="inline-diff">${after}</div>`,
    side_by_side_before_html: `<div>${before}</div>`,
    side_by_side_after_html: `<div>${after}</div>`,
    preview_context_before: "",
    preview_context_after: "",
    context_before: "",
    context_after: "",
    ...context,
  };
}

const SUGGESTION = {
  id: 7,
  post_id: 1,
  status: "pending",
  can_apply: true,
  can_reword: true,
  post_writable: true,
  created_at: CREATED_AT,
  updated_at: CREATED_AT,
  user: {
    id: 2,
    username: "user2",
    avatar_template: "/letter_avatar_proxy/v4/letter/u/f475e1/{size}.png",
  },
  changes: [
    buildChange(11, 0, "Original intro.\n", "Updated intro.\n"),
    buildChange(12, 1, "- red\n", "- crimson\n", {
      context_before: "- green\n",
      context_after: "\nMore text.\n",
    }),
    buildChange(13, 2, "First line\n", "New first line\n"),
    buildChange(14, 3, "Last line\n", "New last line\n", {
      context_before: "kept line\n",
    }),
    buildChange(15, 4, "Gone.\n", ""),
  ],
};

function variants(index, tag, { diff, before, after }) {
  return Object.entries({ diff, before, after })
    .filter(([, html]) => html)
    .map(
      ([variant, html]) =>
        `<${tag} data-suggested-edit-item="${index}" data-suggested-edit-variant="${variant}">${html}</${tag}>`
    )
    .join("");
}

const FILLER = "<p>Unchanged text.</p>".repeat(40);

const FULL_POST = {
  html: [
    variants(0, "p", {
      diff: '<del>Original </del><ins>Updated </ins>intro with <a href="/t/guide/5">a link</a>.',
      before: "Original intro.",
      after: "Updated intro.",
    }),
    "<ul><li>green</li>",
    variants(1, "li", {
      diff: "<del>red</del><ins>crimson</ins>",
      before: "red",
      after: "crimson",
    }),
    "</ul>",
    variants(2, "p", {
      diff: "<ins>New </ins>first line kept line <ins>new </ins>last line",
      before: "First line kept line last line",
      after: "New first line kept line new last line",
    }),
    variants(3, "p", { diff: "<del>Gone.</del>", before: "Gone." }),
    FILLER,
  ].join(""),
  items: [
    { change_ids: [11], kind: "changed", excerpt: "Updated intro." },
    { change_ids: [12], kind: "changed", excerpt: "crimson" },
    { change_ids: [13, 14], kind: "changed", excerpt: "New first line" },
    { change_ids: [15], kind: "removed", excerpt: "Gone." },
  ],
};

const RENDERED_PREVIEW = {
  available: true,
  changes: SUGGESTION.changes.map(({ id, after_text }) => ({
    id,
    available: true,
    inline: `<div class="inline-diff"><p>${after_text}</p></div>`,
    side_by_side: `<div class="revision-content --previous"></div><div class="revision-content --current"><p>${after_text}</p></div>`,
  })),
  gaps: [],
  full_post: FULL_POST,
};

const ReviewHost = <template>
  {{! Something to scroll, without waiting for the decorative entrance. }}
  {{! eslint-disable ember/template-no-forbidden-elements }}
  <style>
    .suggested-edits-review-modal .d-modal__container.is-entering {
      animation-duration: 1ms;
    }

    .suggested-edits-review-modal .d-modal__body {
      height: 400px;
      max-height: 400px;
      overflow-y: auto;
    }
  </style>
  <ModalContainer /><DialogHolder /><DMenus />
</template>;

function shownVariant(index) {
  const shown = findAll(`[data-suggested-edit-item="${index}"]`).filter(
    (node) => !node.hidden
  );
  return [
    ...new Set(shown.map((node) => node.dataset.suggestedEditVariant)),
  ].join();
}

function shownVariants() {
  return FULL_POST.items.map((_, index) => shownVariant(index));
}

function gutterItem(number) {
  return findAll(".suggested-edit-full-post__gutter-item")[number - 1];
}

async function scrollAway() {
  const body = find(".d-modal__body");
  body.scrollTop = body.scrollHeight;
  await waitFor(".suggested-edit-stepper.is-away");
}

module(
  "Integration | Component | Modal | SuggestedEditsReview | FullPost",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      viewModeStore.remove(VIEW_MODE_KEY);
      const a11y = this.owner.lookup("service:a11y");
      this.lastAnnouncement = () => a11y.announcementHistory.at(-1)?.text;
      const matchMedia = window.matchMedia.bind(window);
      sinon
        .stub(window, "matchMedia")
        .callsFake((query) =>
          query.includes("prefers-reduced-motion")
            ? { matches: true }
            : matchMedia(query)
        );

      this.suggestion = SUGGESTION;
      this.loadPreview = () => RENDERED_PREVIEW;
      pretender.get("/suggested-edits/suggestions", () =>
        response({ suggested_edits: [this.suggestion], remaining_count: 0 })
      );
      pretender.get("/suggested-edits/suggestions/7", async () =>
        response({
          suggested_edit: {
            ...this.suggestion,
            rendered_preview: await this.loadPreview(),
          },
        })
      );
      pretender.put("/suggested-edits/suggestions/7/apply", (request) => {
        this.applied = new URLSearchParams(request.requestBody);
        return response({});
      });

      this.showModal = async () => {
        await render(ReviewHost);
        this.owner
          .lookup("service:modal")
          .show(SuggestedEditsReviewModal, { model: { post: { id: 1 } } });
        await settled();
      };
    });

    hooks.afterEach(function () {
      viewModeStore.remove(VIEW_MODE_KEY);
    });

    test("shows the whole post first, with every undecided change as a diff", async function (assert) {
      await this.showModal();

      assert
        .dom(".d-segmented-control__label:first-of-type input")
        .hasValue("full-post", "it is the first mode")
        .isChecked("and the default one");
      assert.deepEqual(
        shownVariants(),
        ["diff", "diff", "diff", "diff"],
        "only the diffs show"
      );
      assert.dom(TITLE).hasText("Changed: Updated intro.");
      assert.dom(DETAIL).hasText("Change 1 of 4");
      assert
        .dom(".suggested-edit-change-item")
        .doesNotExist("there are no separate cards");
      assert.dom(CONTENT).isFocused("it is ready for keys");
    });

    test("uses the mode the reviewer chose before", async function (assert) {
      viewModeStore.set({ key: VIEW_MODE_KEY, value: "source" });
      await this.showModal();

      assert.dom(".source-mode input").isChecked("the choice is kept");
      assert.dom(CONTENT).doesNotExist("the full post isn't shown");
    });

    test("wraps around to an earlier undecided change", async function (assert) {
      await this.showModal();
      await click(gutterItem(4));
      await click(ACCEPT);

      assert.dom(TITLE).hasText("Changed: Updated intro.");
      assert
        .dom(DETAIL)
        .hasText("Change 4 accepted. Back to change 1. Undo", "it says so");

      await click(gutterItem(4));
      assert.dom(TITLE).hasText("Removed: Gone.");
      await click(REMAINING);
      assert
        .dom(TITLE)
        .hasText("Changed: Updated intro.", "the footer goes there too");
    });

    test("shows decided text as it will be saved, and undoes it step by step", async function (assert) {
      await this.showModal();
      await click(ACCEPT);
      assert.dom(TITLE).hasText("Changed: crimson", "the next one is selected");
      assert.dom(DETAIL).hasText("Change 1 accepted. Undo");

      await click(REJECT);
      assert.deepEqual(
        shownVariants(),
        ["after", "before", "diff", "diff"],
        "accepted text is new and rejected text is old"
      );
      assert.dom(REMAINING).hasText("2 remaining");
      assert.dom(APPLY).hasText("Apply 1 change");
      assert.dom(ACCEPT_ALL).hasText("Accept remaining");

      await click(ACCEPT_ALL);
      assert.dom(COMPLETE).exists("everything is decided");

      await click(UNDO);
      assert.deepEqual(
        shownVariants(),
        ["after", "before", "diff", "diff"],
        "accepting the rest is one step"
      );
      assert.dom(TITLE).hasText("Changed: New first line");

      await click(UNDO);
      assert.dom(TITLE).hasText("Changed: crimson", "its change is selected");
      await click(UNDO);
      assert.dom(TITLE).hasText("Changed: Updated intro.");
      assert.dom(UNDO).doesNotExist("nothing is left to undo");
      assert.dom(REMAINING).hasText("4 remaining");
    });

    test("undoes decisions from other modes in order", async function (assert) {
      await this.showModal();
      await click(ACCEPT);
      await click(".inline-mode");
      await click('[data-change-id="11"] .suggested-edit-change-item__reject');
      await click(".full-post-mode");
      assert.strictEqual(
        shownVariant(0),
        "before",
        "the decision carries over"
      );

      await click(UNDO);
      assert.dom(TITLE).hasText("Changed: Updated intro.");
      assert.dom(DETAIL).hasText("Accepted", "it is what it was before");
      assert.dom(REMAINING).hasText("3 remaining");
    });

    test("only scrolls back when deciding a change that is out of view", async function (assert) {
      await this.showModal();
      await scrollAway();
      assert
        .dom(".suggested-edit-stepper__return")
        .hasText("Return to change 1");

      await click(ACCEPT);
      assert.strictEqual(shownVariant(0), "diff", "it isn't decided");
      assert
        .dom(".suggested-edit-stepper")
        .doesNotHaveClass("is-away", "it is back in view");
      assert.dom(REMAINING).hasText("4 remaining");

      await click(ACCEPT);
      assert.strictEqual(shownVariant(0), "after", "now it is");
    });

    test("ignores the second click of a double click and held keys", async function (assert) {
      await this.showModal();
      await click(ACCEPT, { detail: 2 });
      assert.dom(REMAINING).hasText("4 remaining", "a second click is ignored");

      await triggerKeyEvent(CONTENT, "keydown", "A", { repeat: true });
      assert.dom(REMAINING).hasText("4 remaining", "a held key is ignored");

      await triggerKeyEvent(ACCEPT, "keydown", "Enter", { repeat: true });
      assert.dom(REMAINING).hasText("4 remaining", "held Enter is ignored");
    });

    test("returns to the selected change after using another mode", async function (assert) {
      await this.showModal();
      await click(".inline-mode input");
      find(".d-modal__body").scrollTop = find(".d-modal__body").scrollHeight;
      await click(".full-post-mode input");

      assert.dom(".suggested-edit-stepper").doesNotHaveClass("is-away");
    });

    test("works with keys, without triggering any elsewhere", async function (assert) {
      await this.showModal();
      const outside = sinon.spy();
      document.addEventListener("keydown", outside);

      await triggerKeyEvent(CONTENT, "keydown", "J");
      assert.dom(TITLE).hasText("Changed: crimson", "J selects the next");
      await triggerKeyEvent(CONTENT, "keydown", "K");
      assert.dom(TITLE).hasText("Changed: Updated intro.", "K the previous");
      await triggerKeyEvent(CONTENT, "keydown", "A");
      assert.strictEqual(shownVariant(0), "after", "A accepts");
      await triggerKeyEvent(ACCEPT, "keydown", "R");
      assert.strictEqual(shownVariant(1), "before", "R rejects");
      await triggerKeyEvent(ACCEPT, "keydown", "Z");
      assert.strictEqual(shownVariant(1), "diff", "Z undoes");
      assert.true(outside.notCalled, "Discourse doesn't see these keys");

      await triggerKeyEvent(CONTENT, "keydown", "A", { ctrlKey: true });
      await triggerKeyEvent(".modal-close", "keydown", "A");
      assert
        .dom(REMAINING)
        .hasText("3 remaining", "keys with modifiers or elsewhere do nothing");

      await triggerKeyEvent(CONTENT, "keydown", "E");
      assert.dom("textarea").isFocused("E edits");
      await triggerKeyEvent("textarea", "keydown", "A");
      assert.dom("textarea").exists("typing doesn't decide");
      document.removeEventListener("keydown", outside);
    });

    test("saves an edit as accepted and shows it in place", async function (assert) {
      await this.showModal();
      await click(gutterItem(2));
      await click(EDIT);
      assert
        .dom("textarea")
        .hasValue("- crimson", "without the line break that ends it")
        .isFocused("typing can start right away");
      assert.dom(APPLY).isDisabled("applying would lose the text");
      assert.dom(ACCEPT_ALL).isDisabled();
      assert.dom(".suggested-edits-review-footer__discard").isDisabled();
      assert.dom(".inline-mode input").isDisabled("so would another mode");

      await fillIn("textarea", "- *scarlet*");
      await click(SAVE_EDIT);
      await waitFor('[data-suggested-edit-variant="edited"]');

      assert.strictEqual(shownVariant(1), "edited", "the own text shows");
      assert
        .dom('ul > li[data-suggested-edit-variant="edited"] em')
        .hasText("scarlet", "rendered, as an item of the same list");
      assert.dom(REMAINING).hasText("3 remaining");

      await click(gutterItem(4));
      await click(EDIT);
      assert.dom("textarea").hasValue("", "a removed line has no text");
      await fillIn("textarea", "Back.");
      await click(SAVE_EDIT);

      await click(ACCEPT_ALL);
      await click(APPLY);
      assert.strictEqual(
        this.applied.get("change_overrides[12]"),
        "- *scarlet*\n",
        "the own text is applied"
      );
      assert.strictEqual(
        this.applied.get("change_overrides[15]"),
        "Back.\n",
        "a removed line that is replaced doesn't join the next one"
      );
    });

    test("restores edited text when undoing", async function (assert) {
      await this.showModal();
      await click(EDIT);
      await fillIn("textarea", "Mine.");
      await click(SAVE_EDIT);
      await click(UNDO);

      assert.strictEqual(shownVariant(0), "diff", "it is undecided again");
      await click(EDIT);
      assert.dom("textarea").hasValue("Updated intro.", "the edit is gone");
    });

    test("asks before leaving the editor only when text would be lost", async function (assert) {
      await this.showModal();
      await click(EDIT);
      await focus(CANCEL_EDIT);
      await click(CANCEL_EDIT);
      assert.dom(".dialog-body").doesNotExist("nothing was typed yet");
      assert.dom(EDIT).isFocused("focus is back where it was");

      await click(EDIT);
      await fillIn("textarea", "Mine.");

      await click(gutterItem(2));
      assert
        .dom(DIALOG_SAFE)
        .hasText("Keep editing")
        .isFocused("the safe choice has focus");
      await click(DIALOG_SAFE);
      assert.dom("textarea").hasValue("Mine.", "the text is still there");

      await click(gutterItem(2));
      await click(DIALOG_CONFIRM);
      assert.dom("textarea").doesNotExist();
      assert
        .dom(TITLE)
        .hasText("Changed: crimson", "the other one is selected");
    });

    test("treats changes that are shown together as one", async function (assert) {
      await this.showModal();
      await click(gutterItem(3));
      await click(EDIT);
      assert.dom("textarea").exists({ count: 2 }, "each change has its text");
      assert
        .dom(".suggested-edit-item-editor__fields label")
        .exists({ count: 2 }, "with a label")
        .hasText("New text, part 1 of 2");

      await click(SAVE_EDIT);
      assert.dom(REMAINING).hasText("3 remaining", "they count as one");
      assert.dom(APPLY).hasText("Apply 1 change");
      await click(APPLY);
      await click(DIALOG_CONFIRM);

      assert.deepEqual(
        this.applied.getAll("accepted_change_ids[]"),
        ["13", "14"],
        "both are applied"
      );
    });

    test("shows a partly accepted change as decided", async function (assert) {
      await this.showModal();
      await click(".inline-mode");
      await click('[data-change-id="13"] .suggested-edit-change-item__accept');
      await click('[data-change-id="14"] .suggested-edit-change-item__reject');
      await click(".full-post-mode");
      assert.dom(REMAINING).hasText("3 remaining");
      await click(gutterItem(3));

      assert.dom(DETAIL).hasText("Partly accepted");
      assert.strictEqual(shownVariant(2), "diff", "its diff stays visible");
    });

    test("only offers to edit when the reviewer can", async function (assert) {
      this.suggestion = { ...SUGGESTION, can_reword: false };
      await this.showModal();
      await triggerKeyEvent(CONTENT, "keydown", "E");

      assert.dom(ACCEPT).exists("deciding is still possible");
      assert.dom(EDIT).doesNotExist();
      assert.dom("textarea").doesNotExist("the key does nothing either");

      await click(".inline-mode");
      assert.dom(".suggested-edit-change-item__accept").isNotDisabled();
      assert.dom(".suggested-edit-change-item__edit").doesNotExist();
    });

    test("shows the finished post once everything is decided", async function (assert) {
      await this.showModal();
      await click(REJECT);
      await click(ACCEPT_ALL);

      assert.dom(COMPLETE).includesText("Review complete");
      assert.dom(DETAIL).hasText("3 accepted · 1 rejected");
      assert.deepEqual(
        shownVariants(),
        ["before", "after", "after", ""],
        "it reads as it will be saved"
      );
      assert
        .dom(gutterItem(4))
        .hasClass("--hidden-change", "removed text can still be found");
      assert.dom(ACCEPT_ALL).doesNotExist("nothing is left to accept");
      assert.dom(REMAINING).doesNotExist();

      await click(gutterItem(1));
      assert.strictEqual(shownVariant(0), "diff", "a badge reopens a change");
      await click(".suggested-edit-stepper__finish");
      assert.dom(COMPLETE).exists("the finished post is one click away");

      await click(".suggested-edit-stepper__look-through");
      assert.dom(TITLE).hasText("Changed: Updated intro.");
      await click(ACCEPT);
      assert.dom(COMPLETE).exists("changing a decision finishes it again");
      assert.dom(DETAIL).hasText("4 accepted · 0 rejected");
    });

    test("keeps focus in the bar and suggests discarding when everything is rejected", async function (assert) {
      await this.showModal();
      await focus(REJECT);
      for (let i = 0; i < 3; i++) {
        await click(REJECT);
      }
      assert.dom(REJECT).isFocused("it stays on the button");

      await click(REJECT);
      assert
        .dom(TITLE)
        .hasText("Review complete")
        .isFocused("it moves on when the button is gone");

      assert
        .dom(DETAIL)
        .includesText("Nothing will be applied. Discard the suggestion");
      assert.dom(APPLY).isDisabled();
    });

    test("names every change and announces what happens", async function (assert) {
      await this.showModal();
      assert
        .dom(gutterItem(1))
        .hasAria(
          "label",
          "Change 1 of 4: Changed: Updated intro. (Not decided)"
        )
        .hasAria("current", "true");
      assert.dom(gutterItem(2)).doesNotHaveAria("current");
      assert
        .dom(".suggested-edit-overview")
        .hasAria("hidden", "true", "the ticks only decorate");

      await click(ACCEPT);
      assert.true(this.lastAnnouncement().includes("Change 1 accepted."));
      assert.true(
        this.lastAnnouncement().includes(
          "Now on change 2 of 4: Changed: crimson"
        )
      );
      assert
        .dom(gutterItem(1))
        .hasAria("label", "Change 1 of 4: Changed: Updated intro. (Accepted)");

      await click(UNDO);
      assert.true(this.lastAnnouncement().includes("Undone."));
      await click(ACCEPT_ALL);
      assert.true(this.lastAnnouncement().includes("4 changes accepted."));
      assert.true(this.lastAnnouncement().includes("Review complete"));
    });

    test("selects a change when its text is clicked, but follows links", async function (assert) {
      const open = sinon.stub(window, "open");
      await this.showModal();
      await click('[data-suggested-edit-item="1"] ins');
      assert.dom(TITLE).hasText("Changed: crimson", "the text selects it");

      await click('[data-suggested-edit-item="0"] a');
      assert.true(open.calledOnce, "the link opens in a new tab");
      assert.dom(TITLE).hasText("Changed: crimson", "without selecting");
    });

    test("asks before leaving out undecided changes", async function (assert) {
      await this.showModal();
      await click(ACCEPT);
      await click(ACCEPT);
      await click(APPLY);

      assert
        .dom(".dialog-body")
        .hasText(
          "Apply 2 changes and leave out the 2 you haven't decided?",
          "it counts them as shown"
        );
      assert.dom(DIALOG_SAFE).hasText("Keep reviewing").isFocused();
      await click(DIALOG_SAFE);
      assert.strictEqual(this.applied, undefined, "nothing is applied");
      assert.dom(TITLE).hasText("Changed: New first line");
    });

    test("keeps secondary actions in a menu on small screens", async function (assert) {
      sinon
        .stub(this.owner.lookup("service:capabilities"), "viewport")
        .value({ sm: false });
      await this.showModal();
      assert.dom(ACCEPT_ALL).doesNotExist("there is no room for it");

      await click(".suggested-edits-review-footer__more");
      assert.dom(".suggested-edits-review-footer__discard").exists();
      await click(ACCEPT_ALL);
      assert.dom(COMPLETE).exists("it works from the menu");
      assert.dom(ACCEPT_ALL).doesNotExist("the menu is closed");
    });

    test("only allows looking when someone else has to decide", async function (assert) {
      this.suggestion = { ...SUGGESTION, can_apply: false };
      await this.showModal();
      assert.dom(CONTENT).exists("the post still shows");
      assert.dom(ACCEPT).doesNotExist();
      assert.dom(REJECT).doesNotExist();
      assert.dom(EDIT).doesNotExist();

      await click(".suggested-edit-stepper__next");
      assert.dom(TITLE).hasText("Changed: crimson", "stepping works");
      await triggerKeyEvent(CONTENT, "keydown", "A");
      assert.strictEqual(shownVariant(1), "diff", "deciding doesn't");
    });

    test("falls back to inline when the full post isn't available", async function (assert) {
      this.loadPreview = () => ({ ...RENDERED_PREVIEW, full_post: undefined });
      await this.showModal();

      assert.dom(".inline-mode input").isChecked();
      assert.dom(".full-post-mode input").isDisabled();
      assert.dom(".suggested-edit-change-item").exists({ count: 5 });
      assert.dom(".suggested-edit-stepper").doesNotExist();
    });

    test("waits for the full post before anything can be applied", async function (assert) {
      viewModeStore.set({ key: VIEW_MODE_KEY, value: "inline" });
      const { promise, resolve } = Promise.withResolvers();
      this.loadPreview = () => promise;
      await render(ReviewHost);
      this.owner
        .lookup("service:modal")
        .show(SuggestedEditsReviewModal, { model: { post: { id: 1 } } });
      await waitFor(".suggested-edit-change-item__accept");
      find(".suggested-edit-change-item__accept").click();
      await waitFor(".suggested-edit-change-item.--accepted");
      find(".full-post-mode input").click();
      await waitUntil(() => !find(".suggested-edit-change-item"));
      assert.dom(APPLY).isDisabled("what would be applied isn't known yet");
      assert.dom(ACCEPT_ALL).isDisabled();

      resolve(RENDERED_PREVIEW);
      await settled();
      assert.dom(APPLY).isNotDisabled().hasText("Apply 1 change");
      assert.strictEqual(shownVariant(0), "after", "the decision is kept");
    });

    test("doesn't lose the selected change to its own scrolling", async function (assert) {
      await this.showModal();
      await scrollAway();
      await click(".suggested-edit-stepper__position");
      await triggerEvent(".d-modal__body", "scroll");

      assert.dom(".suggested-edit-stepper").doesNotHaveClass("is-away");
      assert.dom(TITLE).hasText("Changed: Updated intro.");
    });
  }
);
