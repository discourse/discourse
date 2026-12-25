import {
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import KeyValueStore from "discourse/lib/key-value-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import SuggestedEditsReviewModal from "discourse/plugins/discourse-suggested-edits/discourse/components/modal/suggested-edits-review";

const UPDATED_AT = "2026-11-12T10:00:00.000Z";
const LATER_UPDATED_AT = "2026-11-12T11:00:00.000Z";

function buildChange(id, position, before, after) {
  return {
    id,
    position,
    before_text: before,
    after_text: after,
    diff_html: `<div class="inline-diff"><del class="diff-del">${before}</del><ins class="diff-ins">${after}</ins></div>`,
    side_by_side_before_html: `<div class="side-by-side-diff__before"><del class="diff-del">${before}</del></div>`,
    side_by_side_after_html: `<div class="side-by-side-diff__after"><ins class="diff-ins">${after}</ins></div>`,
    preview_context_before: "",
    preview_context_after: "",
    context_before: "",
    context_after: "",
  };
}

function buildSuggestion(id, changes, updatedAt = UPDATED_AT) {
  return {
    id,
    post_id: 1,
    status: "pending",
    can_apply: true,
    can_reword: true,
    post_writable: true,
    created_at: UPDATED_AT,
    updated_at: updatedAt,
    user: {
      id: 2,
      username: "user2",
      avatar_template: "/letter_avatar_proxy/v4/letter/u/f475e1/{size}.png",
    },
    changes,
  };
}

const SUGGESTION = buildSuggestion(7, [
  buildChange(11, 0, "Original", "Updated"),
  buildChange(12, 1, "lake.png", "lake-blue.png"),
]);
const OTHER_SUGGESTION = buildSuggestion(8, [
  buildChange(13, 0, "Intro", "Introduction"),
]);
const REVISED_SUGGESTION = buildSuggestion(
  7,
  [buildChange(21, 0, "Original", "Revised")],
  LATER_UPDATED_AT
);

function renderedChange(id, before, after) {
  return {
    id,
    available: true,
    inline: `<div class="inline-diff"><p><del>${before}</del><ins>${after}</ins> post with <a href="/t/guide/5">a link</a>.</p></div>`,
    side_by_side: `<div class="revision-content --previous"><p><del>${before}</del> post.</p></div><div class="revision-content --current"><p><ins>${after}</ins> post with <a href="/t/guide/5">a link</a>.</p></div>`,
  };
}

// Deliberately out of order: the raw id, not the response position, owns a card.
const RENDERED_PREVIEW = {
  available: true,
  changes: [
    renderedChange(
      12,
      '<img src="/images/transparent.png#lake.png" alt="Lake">',
      '<img src="/images/transparent.png#lake-blue.png" alt="Blue lake">'
    ),
    renderedChange(11, "Original", "Updated"),
  ],
};
const OTHER_PREVIEW = {
  available: true,
  changes: [renderedChange(13, "Intro", "Introduction")],
};
const REVISED_PREVIEW = {
  available: true,
  changes: [renderedChange(21, "Original", "Revised")],
};

const CONTEXT_GAPS = [
  {
    id: "start-11",
    before_change_id: 11,
    after_change_id: null,
    raw: "Leading **context**\n\n",
    html: '<p>Leading <strong>context</strong></p><img src="/images/transparent.png#leading.png" alt="Leading">',
  },
  {
    id: "11-12",
    before_change_id: 12,
    after_change_id: 11,
    raw: "Between context\n\n",
    html: '<p>Between context</p><img src="/images/transparent.png#between.png" alt="Between">',
  },
  {
    id: "12-end",
    before_change_id: null,
    after_change_id: 12,
    raw: "Trailing context\n",
    html: '<p>Trailing context</p><img src="/images/transparent.png#trailing.png" alt="Trailing">',
  },
];

const NOT_PENDING_PREVIEW = {
  available: false,
  unavailable_reason: "not_pending",
};

const ReviewHost = <template>
  {{! Keep the real animationend event without waiting for the decorative entrance. }}
  {{! eslint-disable ember/template-no-forbidden-elements }}
  <style>
    .suggested-edits-review-modal .d-modal__container.is-entering {
      animation-duration: 1ms;
    }
  </style>
  <ModalContainer /><DialogHolder />
</template>;

const CANCEL = ".dialog-footer .btn:first-child";
const CONFIRM = ".dialog-footer .btn:last-child";

const VIEW_MODE_KEY = "suggested-edits-view-mode";
const viewModeStore = new KeyValueStore("discourse_suggested_edits_");
const RENDERED_PREVIEW_TIMEOUT =
  SuggestedEditsReviewModal.RENDERED_PREVIEW_TIMEOUT;

module(
  "Integration | Component | Modal | SuggestedEditsReview",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      viewModeStore.set({ key: VIEW_MODE_KEY, value: "side-by-side" });
      const a11y = this.owner.lookup("service:a11y");
      this.lastAnnouncement = () => a11y.announcementHistory.at(-1)?.text;

      this.suggestions = [SUGGESTION];
      this.previewRequests = [];
      this.showResponses = {
        7: () => ({ ...SUGGESTION, rendered_preview: RENDERED_PREVIEW }),
        8: () => ({ ...OTHER_SUGGESTION, rendered_preview: OTHER_PREVIEW }),
      };

      pretender.get("/suggested-edits/suggestions", () =>
        response({ suggested_edits: this.suggestions, remaining_count: 0 })
      );
      pretender.get("/suggested-edits/suggestions/:id", async (request) => {
        this.previewRequests.push({
          id: request.params.id,
          ...request.queryParams,
        });
        const suggestedEdit =
          await this.showResponses[request.params.id](request);
        if (typeof suggestedEdit === "number") {
          return response(suggestedEdit, {});
        }
        return suggestedEdit
          ? response({ suggested_edit: suggestedEdit })
          : response(500, {});
      });
    });

    hooks.afterEach(function () {
      viewModeStore.remove(VIEW_MODE_KEY);
      SuggestedEditsReviewModal.RENDERED_PREVIEW_TIMEOUT =
        RENDERED_PREVIEW_TIMEOUT;
    });

    function useSmallViewport(owner) {
      sinon
        .stub(owner.lookup("service:capabilities"), "viewport")
        .value({ sm: false });
    }

    function openModal(owner) {
      owner
        .lookup("service:modal")
        .show(SuggestedEditsReviewModal, { model: { post: { id: 1 } } });
    }

    async function showModal(owner) {
      await render(ReviewHost);
      openModal(owner);
      await settled();
    }

    test("interleaves leading, between and trailing context with stable actionable cards", async function (assert) {
      const suggestion = buildSuggestion(7, [
        ...SUGGESTION.changes,
        buildChange(14, 2, "End", "New end"),
      ]);
      const gaps = [
        ...CONTEXT_GAPS.slice(0, 2),
        {
          id: "12-14",
          before_change_id: 14,
          after_change_id: 12,
          raw: "Second interval",
          html: "<p>Second interval</p>",
        },
        { ...CONTEXT_GAPS[2], id: "14-end", after_change_id: 14 },
      ];
      this.suggestions = [suggestion];
      this.showResponses[7] = () => ({
        ...suggestion,
        rendered_preview: {
          ...RENDERED_PREVIEW,
          changes: [
            ...RENDERED_PREVIEW.changes,
            renderedChange(14, "End", "New end"),
          ],
          gaps: [...gaps].reverse(),
        },
      });
      await showModal(this.owner);
      const items = findAll(".suggested-edits-review-modal__changes > *").map(
        (element) => element.dataset.contextId ?? element.dataset.changeId
      );
      assert.deepEqual(
        items,
        ["start-11", "11", "11-12", "12", "12-14", "14", "14-end"],
        "all positions are placed by raw ids, not response order"
      );
      assert
        .dom(".suggested-edit-context__toggle")
        .exists(
          { count: 4 },
          "leading, two between and trailing controls appear once"
        );
      for (const button of findAll(".suggested-edit-context__toggle")) {
        assert
          .dom(button)
          .hasText("Expand", "no counts or extra visible prose")
          .hasAttribute(
            "aria-expanded",
            "false",
            "all context starts collapsed"
          );
      }
      assert
        .dom(".suggested-edit-context img")
        .doesNotExist("no omitted image is mounted while closed");
      assert
        .dom(".suggested-edit-change-item")
        .exists({ count: 3 }, "context adds no extra decision cards");
      await click('[data-context-id="start-11"] button');
      await click('[data-context-id="14-end"] button');
      assert
        .dom('[data-context-id="start-11"] .suggested-edit-context__side')
        .exists({ count: 2 }, "leading content is accessible on both sides");
      assert
        .dom('[data-context-id="14-end"] .suggested-edit-context__side')
        .exists({ count: 2 }, "trailing content is accessible on both sides");
    });

    test("keeps unsaved edits and decisions when gaps expand or view modes change", async function (assert) {
      this.showResponses[7] = () => ({
        ...SUGGESTION,
        rendered_preview: { ...RENDERED_PREVIEW, gaps: CONTEXT_GAPS },
      });
      await showModal(this.owner);
      await click('[data-change-id="11"] .suggested-edit-change-item__accept');
      await click('[data-change-id="12"] .suggested-edit-change-item__reject');
      await click('[data-change-id="12"] .suggested-edit-change-item__edit');
      assert
        .dom('[data-change-id="11"] .suggested-edit-change-item__edit')
        .isDisabled("one change is edited at a time");
      await fillIn("textarea", "Unsaved reviewer edit");
      const editor = find("textarea");
      const card = find('[data-change-id="11"]');
      await click('[data-context-id="11-12"] button');
      await click(".inline-mode");
      assert
        .dom('[data-context-id="11-12"] button')
        .hasText("Collapse", "expanded state survives Inline");
      assert
        .dom('[data-context-id="11-12"] img')
        .exists({ count: 1 }, "inline mounts context once");
      await click(".source-mode");
      assert
        .dom('[data-context-id="11-12"] pre')
        .hasText(
          CONTEXT_GAPS[1].raw.trim(),
          "Source shows the exact interval as text"
        );
      assert
        .dom('[data-context-id="11-12"] img')
        .doesNotExist("Source never renders context images");
      assert.strictEqual(
        find("textarea"),
        editor,
        "view and context changes do not remount the editor"
      );
      assert
        .dom(editor)
        .hasValue("Unsaved reviewer edit", "unsaved editText is intact");
      assert.strictEqual(
        find('[data-change-id="11"]'),
        card,
        "card DOM identity is stable"
      );
      assert
        .dom(card)
        .hasClass("--accepted", "accepted decisions survive expansion");
      assert
        .dom('[data-change-id="12"]')
        .hasClass("--rejected", "rejected decisions survive expansion");
      await click(".side-by-side-mode");
      assert
        .dom('[data-context-id="11-12"] button')
        .hasText(
          "Collapse",
          "expanded state survives the return to rendered view"
        );
      assert.strictEqual(
        this.previewRequests.length,
        1,
        "mode and context toggles never fetch or cook fragments"
      );
    });

    test("suppresses overlapping legacy context with valid gaps and preserves it without the envelope", async function (assert) {
      const changes = SUGGESTION.changes.map((change) => ({
        ...change,
        context_before: "Previous hunk must not leak ".repeat(30),
        preview_context_before: "must not leak ",
        context_after: "Next hunk must not leak ".repeat(30),
        preview_context_after: "Next hunk ",
      }));
      const suggestion = { ...SUGGESTION, changes };
      this.suggestions = [suggestion];
      this.showResponses[7] = () => ({
        ...suggestion,
        rendered_preview: { available: true, changes: [], gaps: CONTEXT_GAPS },
      });
      await showModal(this.owner);
      assert
        .dom(
          ".suggested-edit-change-item__context, .suggested-edit-change-item__expand"
        )
        .doesNotExist(
          "fallback cards never cross a neighboring hunk when exact gaps exist"
        );
      await click(".source-mode");
      assert
        .dom(
          ".suggested-edit-change-item__context, .suggested-edit-change-item__expand"
        )
        .doesNotExist("Source has only unified exact context");
      await click('[data-context-id="start-11"] button');
      assert
        .dom('[data-context-id="start-11"] pre')
        .hasText(
          CONTEXT_GAPS[0].raw.trim(),
          "leading raw context appears only once"
        );
      this.owner.lookup("service:modal").close();
      await settled();
      this.showResponses[7] = () => ({
        ...suggestion,
        rendered_preview: { available: true, changes: [] },
      });
      openModal(this.owner);
      await settled();
      assert
        .dom(".suggested-edit-change-item__context")
        .exists(
          { count: 8 },
          "missing gap envelopes retain the legacy source context"
        );
      assert
        .dom(".suggested-edit-change-item__expand")
        .exists(
          { count: 4 },
          "legacy expansion remains available when exact gaps cannot load"
        );
    });

    test("accepts the remaining changes without overriding a rejection", async function (assert) {
      await showModal(this.owner);
      const acceptAll = ".suggested-edits-review-footer__accept-all";
      assert.dom(acceptAll).hasText("Accept all");

      await click('[data-change-id="11"] .suggested-edit-change-item__reject');
      assert.dom(acceptAll).hasText("Accept remaining");
      await click(acceptAll);

      assert
        .dom('[data-change-id="11"]')
        .hasClass("--rejected", "the rejection is kept");
      assert.dom('[data-change-id="12"]').hasClass("--accepted");
    });

    test("asks before losing decisions, applying only some or discarding", async function (assert) {
      const close = ".suggested-edits-review-modal .modal-close";
      await showModal(this.owner);
      await click(close);
      assert
        .dom(".suggested-edits-review-modal")
        .doesNotExist("nothing was decided yet");

      // An unexpected request would fail, as none is stubbed.
      await showModal(this.owner);
      await click(".suggested-edit-change-item__accept");
      await click(".suggested-edits-review-footer__apply");
      assert
        .dom(".dialog-body")
        .hasText("Apply 1 change and leave out the one you haven't decided?");
      await click(CANCEL);

      await click(".suggested-edits-review-footer__discard");
      assert.dom(".dialog-body").includesText("None of its changes");
      await click(CANCEL);

      await click(close);
      await click(CANCEL);
      assert
        .dom(".suggested-edit-change-item.--accepted")
        .exists("cancelling keeps the decision");

      await click(close);
      await click(CONFIRM);
      assert.dom(".suggested-edits-review-modal").doesNotExist();
    });

    test("shows rendered text and images beside their own decisions and switches to exact source", async function (assert) {
      await showModal(this.owner);

      assert.deepEqual(
        this.previewRequests,
        [{ id: "7", include_rendered_preview: "true" }],
        "one shared opt-in request"
      );
      assert
        .dom(".side-by-side-mode input")
        .isChecked("the current view is selected");
      const textCard = '[data-change-id="11"]';
      const imageCard = '[data-change-id="12"]';
      assert
        .dom(textCard)
        .hasAttribute("role", "group")
        .hasAttribute(
          "aria-label",
          "Change 1",
          "the first card has a concise accessible group name"
        );
      assert
        .dom(imageCard)
        .hasAttribute("role", "group")
        .hasAttribute(
          "aria-label",
          "Change 2",
          "each card has a unique group name"
        );
      assert
        .dom(`${textCard} .suggested-edit-preview__body .--current ins`)
        .hasText("Updated", "text preview matches its exact raw id");
      assert
        .dom(`${imageCard} .suggested-edit-preview__body .--current img`)
        .hasAttribute(
          "src",
          "/images/transparent.png#lake-blue.png",
          "the changed image is actually rendered in its card"
        );
      for (const card of [textCard, imageCard]) {
        for (const action of ["accept", "edit", "reject"]) {
          assert
            .dom(`${card} .suggested-edit-change-item__${action}`)
            .exists(`${action} belongs to the preview card`);
        }
      }
      assert
        .dom(".suggested-edit-preview")
        .exists(
          { count: 2 },
          "only card renderers exist after success; no empty global status wrapper"
        );
      assert
        .dom(".suggested-edits-review-modal__changes-title")
        .doesNotExist("no separate decision-list heading");
      assert
        .dom(
          ".suggested-edits-review-modal__changes > .suggested-edit-change-item"
        )
        .exists({ count: 2 }, "the existing list owns all cards");
      assert
        .dom(".suggested-edit-change-item__diff")
        .doesNotExist("no duplicate raw diff in rendered view");

      await click(".source-mode");
      assert
        .dom(".suggested-edit-preview__body")
        .doesNotExist("source uses raw hunks, not full-source previews");
      assert.dom(".source-mode input").isChecked();
      assert
        .dom(textCard)
        .hasAttribute(
          "aria-label",
          "Change 1",
          "source cards retain accessible context"
        );
      assert
        .dom(".suggested-edit-change-item__diff.--side-by-side")
        .exists({ count: 2 }, "desktop source stays side by side");
      assert
        .dom(`${imageCard} .suggested-edit-change-item__diff`)
        .includesText("lake-blue.png", "exact image source is shown");

      await click(".inline-mode");
      assert
        .dom(".suggested-edit-preview__body.--inline .inline-diff")
        .exists({ count: 2 }, "both cards switch inline");
      assert
        .dom(".suggested-edit-change-item__diff.--side-by-side")
        .doesNotExist();
      assert.strictEqual(
        this.previewRequests.length,
        1,
        "switching modes reuses the cache"
      );
    });

    test("keeps unavailable, missing and visually equivalent hunks as exact source cards", async function (assert) {
      this.suggestions = [
        buildSuggestion(7, [
          ...SUGGESTION.changes,
          buildChange(99, 2, "**same**", "__same__"),
          buildChange(100, 3, "Old", "New"),
        ]),
      ];
      this.showResponses[7] = () => ({
        ...this.suggestions[0],
        rendered_preview: {
          available: true,
          changes: [
            {
              id: 99,
              available: false,
              unavailable_reason: "no_visible_change",
            },
            { id: 12, available: false, unavailable_reason: "too_complex" },
            renderedChange(999, "Wrong", "Unrelated"),
            renderedChange(100, "Old", "New"),
          ],
        },
      });
      await showModal(this.owner);
      assert
        .dom(".suggested-edit-change-item")
        .exists({ count: 4 }, "no raw hunk disappears");
      assert
        .dom(".suggested-edit-preview__body")
        .exists({ count: 1 }, "unrelated ids never fill a missing preview");
      assert
        .dom('[data-change-id="100"] .suggested-edit-preview__body')
        .exists("the available card is still rendered");
      assert
        .dom('[data-change-id="11"] .suggested-edit-change-item__diff')
        .includesText("Updated", "missing preview uses its exact source");
      assert
        .dom('[data-change-id="12"] .suggested-edit-change-item__source-notice')
        .hasText(
          "Rendered preview unavailable. Source shown.",
          "local complexity fallback is concise"
        );
      assert
        .dom('[data-change-id="99"] .suggested-edit-change-item__source-notice')
        .hasText(
          "No visible difference. Source shown.",
          "visible equivalence is not described as no raw change"
        );
      assert
        .dom('[data-change-id="99"] .suggested-edit-change-item__diff')
        .includesText("__same__", "the raw change remains reviewable");
      assert
        .dom(".suggested-edit-preview__fallback")
        .doesNotExist("local fallback has no repeated global failure");
      assert
        .dom(".suggested-edit-preview__retry")
        .doesNotExist("individual cards do not retry independently");
      await click('[data-change-id="11"] .suggested-edit-change-item__accept');
      assert
        .dom('[data-change-id="11"]')
        .hasClass("--accepted", "source cards can be decided");
      await click(".source-mode");
      assert
        .dom(".suggested-edit-change-item__source-notice")
        .doesNotExist("source mode needs no preview notices");
    });

    test("keeps mobile views to a single column", async function (assert) {
      useSmallViewport(this.owner);

      await showModal(this.owner);

      assert.dom(".side-by-side-mode").doesNotExist();
      assert.dom(".inline-mode input").isChecked();
      assert
        .dom(".suggested-edit-preview__body.--inline .inline-diff")
        .exists();
      assert
        .dom(".suggested-edit-change-item__diff.--side-by-side")
        .doesNotExist();

      await click(".source-mode");

      assert
        .dom(".suggested-edits-review-modal")
        .doesNotHaveClass("--side-by-side");
      assert
        .dom(".suggested-edit-preview__body")
        .doesNotExist("mobile source uses raw cards");
      assert
        .dom(".suggested-edit-change-item__diff")
        .exists({ count: 2 }, "both exact raw hunks remain");
      assert
        .dom(".suggested-edit-change-item__diff.--side-by-side")
        .doesNotExist("mobile source stays inline");
    });

    test("partial acceptance sends exact raw ids and reviewer overrides replace stale rendered proposals", async function (assert) {
      let applied;
      pretender.put("/suggested-edits/suggestions/:id/apply", (request) => {
        applied = new URLSearchParams(request.requestBody);
        return response(204, "");
      });
      await showModal(this.owner);
      await click('[data-change-id="12"] .suggested-edit-change-item__accept');
      await click('[data-change-id="11"] .suggested-edit-change-item__reject');
      await click(".suggested-edits-review-footer__apply");
      assert.deepEqual(
        applied.getAll("accepted_change_ids[]"),
        ["12"],
        "selection uses the raw id despite reversed preview order"
      );

      await showModal(this.owner);
      await click('[data-change-id="11"] .suggested-edit-change-item__edit');
      assert
        .dom('[data-change-id="11"] .suggested-edit-preview__body')
        .doesNotExist("editing hides the submitted preview");
      await fillIn(
        ".suggested-edit-change-item__editor-textarea",
        "Reviewer text"
      );
      await click(".suggested-edit-change-item__save-edit");
      assert
        .dom('[data-change-id="11"] .suggested-edit-preview__body')
        .doesNotExist("an override never shows stale rendered text");
      assert
        .dom('[data-change-id="11"] .suggested-edit-change-item__edited-text')
        .hasText("Reviewer text", "the explicit edited source is shown");
      assert.dom(".suggested-edit-change-item__edited-badge").exists();
      assert
        .dom('[data-change-id="12"] .suggested-edit-preview__body')
        .exists("other cards keep their preview");
      await click(".suggested-edits-review-footer__apply");
      await click(CONFIRM);
      assert.deepEqual(
        applied.getAll("accepted_change_ids[]"),
        ["11"],
        "only the edited raw change is accepted"
      );
      assert.strictEqual(
        applied.get("change_overrides[11]"),
        "Reviewer text",
        "the override uses that raw id"
      );
    });

    test("replaces a revised suggestion and resets its decisions", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      this.showResponses[7] = async () => {
        await gate;
        return { ...REVISED_SUGGESTION, rendered_preview: REVISED_PREVIEW };
      };

      await render(ReviewHost);
      openModal(this.owner);
      await waitFor(".suggested-edit-change-item__accept");

      document.querySelector(".suggested-edit-change-item__accept").click();
      await waitFor(".suggested-edit-change-item.--accepted");

      release();
      await settled();

      assert.dom(".suggested-edit-change-item").exists({ count: 1 });
      assert.dom(".suggested-edit-change-item").includesText("Revised");
      assert.dom(".suggested-edit-change-item.--accepted").doesNotExist();
    });

    test("keeps decisions on the selected suggestion when another one is refreshed", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      this.suggestions = [SUGGESTION, OTHER_SUGGESTION];
      this.showResponses[7] = async () => {
        await gate;
        return { ...REVISED_SUGGESTION, rendered_preview: REVISED_PREVIEW };
      };

      await render(ReviewHost);
      openModal(this.owner);
      await waitFor(".suggested-edits-review-modal__nav button");

      document
        .querySelectorAll(".suggested-edits-review-modal__nav button")[1]
        .click();
      await waitUntil(() =>
        document
          .querySelector(".suggested-edits-review-modal__nav-label")
          ?.textContent.includes("2 / 2")
      );
      await waitFor(".suggested-edit-preview__body");

      document.querySelector(".suggested-edit-change-item__accept").click();
      await waitFor(".suggested-edit-change-item.--accepted");

      release();
      await settled();

      assert
        .dom(".suggested-edit-change-item.--accepted")
        .includesText("Introduction", "the selected suggestion is untouched");
      assert.strictEqual(
        this.lastAnnouncement(),
        undefined,
        "another suggestion's refresh is not announced"
      );

      await click(".suggested-edits-review-modal__nav button");
      await click(CONFIRM);

      assert.dom(".suggested-edit-change-item").exists({ count: 1 });
      assert.dom(".suggested-edit-change-item").includesText("Revised");
      assert.strictEqual(
        this.previewRequests.filter(({ id }) => id === "7").length,
        1,
        "the refreshed preview is reused"
      );
    });

    test("retries a preview that failed to load", async function (assert) {
      this.suggestions = [SUGGESTION, OTHER_SUGGESTION];
      let failures = 1;
      this.showResponses[7] = () =>
        failures-- > 0
          ? null
          : { ...SUGGESTION, rendered_preview: RENDERED_PREVIEW };

      await showModal(this.owner);

      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("couldn't be loaded");
      assert.dom(".suggested-edit-change-item").exists({ count: 2 });
      assert
        .dom(".suggested-edit-preview__fallback")
        .exists({ count: 1 }, "one global notice for all cards");
      assert
        .dom(".suggested-edit-preview__retry")
        .exists({ count: 1 }, "one shared retry control");
      assert
        .dom(".suggested-edit-change-item .suggested-edit-preview__fallback")
        .doesNotExist("global errors are not repeated in cards");

      const [previous, next] = document.querySelectorAll(
        ".suggested-edits-review-modal__nav button"
      );
      await click(next);
      await click(previous);

      assert.dom(".suggested-edit-preview__fallback").doesNotExist();
      assert.dom(".suggested-edit-preview__body.--side-by-side").exists();
    });

    test("retries a failed preview in place, keeping focus and decisions", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      this.showResponses[7] = async () => {
        switch (this.previewRequests.length) {
          case 1:
            return null;
          case 2:
            await gate;
            return null;
          default:
            return { ...SUGGESTION, rendered_preview: RENDERED_PREVIEW };
        }
      };

      await showModal(this.owner);

      assert.true(
        this.lastAnnouncement().includes("couldn't be loaded"),
        "the failure is announced"
      );

      await click(".suggested-edit-change-item__accept");

      assert.dom(".suggested-edits-review-modal__nav").doesNotExist();
      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("couldn't be loaded");

      const retry = document.querySelector(".suggested-edit-preview__retry");
      retry.focus();
      retry.click();
      await waitFor(".suggested-edit-preview__retry[aria-disabled='true']");

      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("couldn't be loaded", "the notice stays while retrying");
      assert.dom(".suggested-edit-preview .spinner").exists();
      assert
        .dom(".suggested-edit-preview__retry")
        .isFocused("the retry control keeps focus while loading")
        .hasText("Loading…")
        .isNotDisabled();
      retry.click();

      release();
      await settled();

      assert.strictEqual(
        document.querySelector(".suggested-edit-preview__retry"),
        retry,
        "a failed retry keeps the same control"
      );
      assert
        .dom(retry)
        .isFocused()
        .hasText("Retry")
        .doesNotHaveAttribute("aria-disabled");

      await click(retry);

      assert.dom(".suggested-edit-preview__fallback").doesNotExist();
      assert
        .dom(".suggested-edit-preview__body.--side-by-side")
        .isFocused("focus moves to the loaded preview");
      assert
        .dom(".suggested-edit-change-item.--accepted")
        .exists({ count: 1 }, "the decision survives the retries");
      assert.strictEqual(
        this.previewRequests.length,
        3,
        "a loading retry can't be repeated"
      );
    });

    test("times out a hung preview and ignores its late response", async function (assert) {
      SuggestedEditsReviewModal.RENDERED_PREVIEW_TIMEOUT = 50;
      const { promise: hung, resolve: releaseHung } = Promise.withResolvers();
      const { promise: lateLoad, resolve: markLateLoad } =
        Promise.withResolvers();
      this.showResponses[7] = async (request) => {
        if (this.previewRequests.length === 1) {
          request.addEventListener("load", markLateLoad);
          await hung;
          return { ...REVISED_SUGGESTION, rendered_preview: REVISED_PREVIEW };
        }
        return { ...SUGGESTION, rendered_preview: RENDERED_PREVIEW };
      };

      await render(ReviewHost);
      openModal(this.owner);
      await waitFor(".suggested-edit-preview__retry");

      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("couldn't be loaded");

      await click(".suggested-edit-change-item__accept");
      await click(".suggested-edit-preview__retry");

      assert.dom(".suggested-edit-preview__body.--side-by-side").exists();
      assert.dom(".suggested-edit-change-item.--accepted").exists({ count: 1 });

      releaseHung();
      await lateLoad;
      await settled();

      assert
        .dom(".suggested-edit-change-item")
        .exists({ count: 2 }, "the late response does not replace the record");
      assert.dom(".suggested-edit-change-item.--accepted").exists({ count: 1 });
    });

    test("refreshes a status change that keeps the same timestamp", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      this.showResponses[7] = async () => {
        await gate;
        return {
          ...SUGGESTION,
          status: "stale",
          rendered_preview: NOT_PENDING_PREVIEW,
        };
      };

      await render(ReviewHost);
      openModal(this.owner);
      await waitFor(".suggested-edit-change-item__accept");

      document.querySelector(".suggested-edit-change-item__accept").click();
      await waitFor(".suggested-edit-change-item.--accepted");
      find(".source-mode input").focus();

      release();
      await settled();

      assert.true(
        this.lastAnnouncement().includes(
          "This post was edited since this suggestion was made"
        )
      );
      assert
        .dom(".source-mode input")
        .isFocused("focus on a control that stays usable is kept");
      assert
        .dom(".suggested-edits-stale-warning .btn")
        .hasText("Discard suggestion");
      assert.dom(".suggested-edits-review-footer__discard").isNotDisabled();
      assert
        .dom(".suggested-edits-review-modal__resolved-notice")
        .doesNotExist();
      assert.dom(".suggested-edit-change-item.--accepted").doesNotExist();
      assert.dom(".suggested-edit-change-item__accept").isDisabled();
      assert.dom(".suggested-edits-review-footer__accept-all").isDisabled();
      assert.dom(".suggested-edits-review-footer__apply").isDisabled();
    });

    test("disables a suggestion that was applied after the list loaded", async function (assert) {
      this.showResponses[7] = () => ({
        ...SUGGESTION,
        status: "applied",
        updated_at: LATER_UPDATED_AT,
        rendered_preview: NOT_PENDING_PREVIEW,
      });

      await showModal(this.owner);

      assert
        .dom(".suggested-edits-review-modal__resolved-notice")
        .includesText("has already been applied");
      assert.dom(".suggested-edits-stale-warning").doesNotExist();
      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("no longer pending");
      assert.dom(".suggested-edit-preview__retry").doesNotExist();
      assert.dom(".suggested-edit-change-item__accept").isDisabled();
      assert.dom(".suggested-edit-change-item__edit").isDisabled();
      assert.dom(".suggested-edit-change-item__reject").isDisabled();
      assert.dom(".suggested-edits-review-footer__accept-all").isDisabled();
      assert.dom(".suggested-edits-review-footer__apply").isDisabled();
      assert.dom(".suggested-edits-review-footer__discard").isDisabled();
    });

    test("announces a background resolution and moves lost focus to its notice", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      this.showResponses[7] = async () => {
        await gate;
        return {
          ...SUGGESTION,
          status: "withdrawn",
          rendered_preview: NOT_PENDING_PREVIEW,
        };
      };

      await render(ReviewHost);
      openModal(this.owner);
      await waitFor(".suggested-edit-change-item__accept");
      document.querySelector(".suggested-edit-change-item__accept").focus();

      release();
      await settled();

      assert.true(
        this.lastAnnouncement().includes("was withdrawn by its author")
      );
      assert
        .dom(".suggested-edits-review-modal__resolved-notice")
        .isFocused("focus moves from the disabled control to the notice");
    });

    test("only allows discarding suggestions on posts that can't be edited this way", async function (assert) {
      this.showResponses[7] = () => ({
        ...SUGGESTION,
        rendered_preview: {
          available: false,
          unavailable_reason: "unsupported_post",
        },
      });

      await showModal(this.owner);

      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("can only be discarded");
      assert.true(this.lastAnnouncement().includes("can only be discarded"));
      assert.dom(".suggested-edit-change-item__accept").isDisabled();
      assert.dom(".suggested-edit-change-item__edit").isDisabled();
      assert.dom(".suggested-edit-change-item__reject").isDisabled();
      assert.dom(".suggested-edits-review-footer__accept-all").isDisabled();
      assert.dom(".suggested-edits-review-footer__apply").isDisabled();
      assert.dom(".suggested-edits-review-footer__discard").isNotDisabled();
    });

    test("asks the reviewer to wait when previews are rate limited", async function (assert) {
      this.showResponses[7] = () => 429;

      await showModal(this.owner);

      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("Wait a minute before you retry");
      assert.true(
        this.lastAnnouncement().includes("Wait a minute before you retry")
      );
      assert.dom(".suggested-edit-preview__retry").isNotDisabled();
      assert.dom(".suggested-edit-change-item__accept").isNotDisabled();
    });

    test("discards the suggestion it was asked to while the request is pending", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      const dismissed = [];
      pretender.put(
        "/suggested-edits/suggestions/:id/dismiss",
        async (request) => {
          dismissed.push(request.params.id);
          await gate;
          return response(204, "");
        }
      );
      this.suggestions = [SUGGESTION, OTHER_SUGGESTION];

      await showModal(this.owner);
      await click(".suggested-edit-change-item__accept");

      await click(".suggested-edits-review-footer__discard");
      find(CONFIRM).click();
      await waitFor(".suggested-edits-review-footer__discard[disabled]");

      const next = document.querySelectorAll(
        ".suggested-edits-review-modal__nav button"
      )[1];
      assert.dom(next).isDisabled("navigation waits for the discard");
      assert.dom(".suggested-edits-review-footer__apply").isDisabled();
      assert.dom(".suggested-edits-review-footer__accept-all").isDisabled();
      assert.dom(".suggested-edit-change-item__edit").isDisabled();
      assert.dom(".suggested-edit-change-item__reject").isDisabled();
      assert.dom(".suggested-edit-change-item.--accepted").exists({ count: 1 });

      next.click();
      document.querySelector(".suggested-edits-review-footer__discard").click();
      release();
      await settled();

      assert.deepEqual(
        dismissed,
        ["7"],
        "the selected suggestion is discarded once"
      );
      assert.dom(".suggested-edits-review-modal__nav").doesNotExist();
      assert.dom(".suggested-edit-change-item").exists({ count: 1 });
      assert
        .dom(".suggested-edit-change-item")
        .includesText("Introduction", "the other suggestion remains");
      assert.dom(".suggested-edits-review-footer__discard").isNotDisabled();
    });

    test("ignores a late preview after the modal is closed", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      this.showResponses[7] = async () => {
        await gate;
        return { ...REVISED_SUGGESTION, rendered_preview: REVISED_PREVIEW };
      };
      await render(ReviewHost);
      openModal(this.owner);
      await waitFor(".suggested-edit-change-item__accept");
      const modal = this.owner.lookup("service:modal");
      modal.close();
      await waitUntil(
        () => !document.querySelector(".suggested-edits-review-modal")
      );
      release();
      await settled();
      assert
        .dom(".suggested-edits-review-modal")
        .doesNotExist("a late result never reopens the review");
      assert.strictEqual(
        this.lastAnnouncement(),
        undefined,
        "closed reviews do not announce late refreshes"
      );
      assert.strictEqual(
        this.previewRequests.length,
        1,
        "closing does not trigger another request"
      );
    });

    test("does nothing more when the review is closed during a discard", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      pretender.put("/suggested-edits/suggestions/:id/dismiss", async () => {
        await gate;
        return response(204, "");
      });
      this.suggestions = [SUGGESTION, OTHER_SUGGESTION];
      const modal = this.owner.lookup("service:modal");
      await render(ReviewHost);
      openModal(this.owner);
      await settled();

      await click(".suggested-edits-review-footer__discard");
      find(CONFIRM).click();
      await waitFor(".suggested-edits-review-footer__discard[disabled]");
      modal.close();
      await waitUntil(
        () => !document.querySelector(".suggested-edits-review-modal")
      );
      const close = sinon.spy(modal, "close");

      release();
      await settled();

      assert.true(close.notCalled, "the review isn't closed again");
      assert.strictEqual(
        this.previewRequests.length,
        1,
        "no preview loads after closing"
      );
      assert.dom(".suggested-edits-review-modal").doesNotExist();
    });

    test("explains when only someone else can approve the suggestion", async function (assert) {
      const suggestion = { ...SUGGESTION, can_apply: false };
      this.suggestions = [suggestion];
      this.showResponses[7] = () => ({
        ...suggestion,
        rendered_preview: RENDERED_PREVIEW,
      });

      await showModal(this.owner);

      assert
        .dom(".suggested-edits-review-modal__own-notice")
        .includesText("someone else has to approve");
      assert.dom(".suggested-edit-change-item__accept").isDisabled();
      assert.dom(".suggested-edits-review-footer__accept-all").isDisabled();
      assert.dom(".suggested-edits-review-footer__discard").isNotDisabled();
    });

    test("only allows discarding while the post can't be edited", async function (assert) {
      const suggestion = {
        ...SUGGESTION,
        can_apply: false,
        can_reword: false,
        post_writable: false,
      };
      this.suggestions = [suggestion];
      this.showResponses[7] = () => ({
        ...suggestion,
        rendered_preview: RENDERED_PREVIEW,
      });

      await showModal(this.owner);

      assert.dom(".suggested-edits-review-modal__read-only-notice").exists();
      assert.dom(".suggested-edits-review-modal__own-notice").doesNotExist();
      assert.dom(".suggested-edit-change-item__accept").isDisabled();
      assert.dom(".suggested-edits-review-footer__discard").isNotDisabled();
    });

    test("loads further suggestions as the reviewer reaches them", async function (assert) {
      const THIRD_SUGGESTION = { ...OTHER_SUGGESTION, id: 9 };
      this.showResponses[9] = () => ({
        ...THIRD_SUGGESTION,
        rendered_preview: OTHER_PREVIEW,
      });
      const { promise: gate, resolve: release } = Promise.withResolvers();
      const pages = {
        undefined: { suggested_edits: [SUGGESTION], remaining_count: 2 },
        7: { suggested_edits: [OTHER_SUGGESTION], remaining_count: 1 },
        8: { suggested_edits: [THIRD_SUGGESTION], remaining_count: 0 },
      };
      pretender.get("/suggested-edits/suggestions", async (request) => {
        const afterId = request.queryParams.after_id;
        if (afterId === "7") {
          await gate;
        }
        return response(pages[afterId]);
      });
      pretender.put("/suggested-edits/suggestions/:id/dismiss", () =>
        response(204, "")
      );
      const label = ".suggested-edits-review-modal__nav-label";

      await showModal(this.owner);
      assert.dom(label).hasText("1 / 3", "counts the ones not loaded yet");

      find(".suggested-edits-review-modal__nav button:last-of-type").click();
      await waitFor(".suggested-edits-review-footer__discard[disabled]");
      assert
        .dom(".suggested-edit-change-item__edit")
        .isDisabled("nothing can be started and lost while the page loads");
      release();
      await settled();
      assert.dom(label).hasText("2 / 3");
      assert.dom('[data-change-id="13"]').exists("shows the next page");

      await click(".suggested-edits-review-footer__discard");
      await click(CONFIRM);
      assert.dom(label).hasText("2 / 2", "discarding also loads the next one");
      assert.strictEqual(this.previewRequests.at(-1).id, "9");
    });

    test("does nothing more when closed while the list loads", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      pretender.get("/suggested-edits/suggestions", async () => {
        await gate;
        return response({ suggested_edits: [SUGGESTION], remaining_count: 0 });
      });
      await render(ReviewHost);
      openModal(this.owner);
      await waitFor(".suggested-edits-review-modal");
      this.owner.lookup("service:modal").close();
      await waitUntil(() => !find(".suggested-edits-review-modal"));

      release();
      await settled();

      assert.strictEqual(this.previewRequests.length, 0, "loads no preview");
    });

    test("does not keep an edit that matches the suggested text", async function (assert) {
      let applied;
      pretender.put("/suggested-edits/suggestions/:id/apply", (request) => {
        applied = new URLSearchParams(request.requestBody);
        return response(204, "");
      });

      await showModal(this.owner);
      await click(".suggested-edits-review-footer__accept-all");
      await click(".suggested-edit-change-item__edit");
      await click(".suggested-edit-change-item__save-edit");

      assert
        .dom('[data-change-id="11"] .suggested-edit-preview__body')
        .exists("an unchanged edit restores its preview");
      assert.dom(".suggested-edit-change-item__edited-text").doesNotExist();

      await click(".suggested-edits-review-footer__apply");

      assert.deepEqual(applied.getAll("accepted_change_ids[]"), ["11", "12"]);
      assert.false(
        [...applied.keys()].some((key) => key.startsWith("change_overrides")),
        "no override is sent"
      );
    });

    test("falls back to the source changes when no preview is available", async function (assert) {
      this.showResponses[7] = () => ({
        ...SUGGESTION,
        rendered_preview: {
          available: false,
          unavailable_reason: "post_changed",
        },
      });

      await showModal(this.owner);

      assert
        .dom(".suggested-edit-preview__fallback")
        .includesText("Review the source changes below");
      assert.dom(".suggested-edit-preview__body").doesNotExist();
      assert.dom(".suggested-edit-change-item__accept").exists({ count: 2 });
    });
  }
);
