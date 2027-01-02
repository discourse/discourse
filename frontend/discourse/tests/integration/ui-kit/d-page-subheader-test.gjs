import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  render,
  rerender,
  resetOnerror,
  settled,
  setupOnerror,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

module("Integration | ui-kit | DPageSubheader", function (hooks) {
  setupRenderingTest(hooks);

  test("@titleLabel", async function (assert) {
    await render(
      <template><DPageSubheader @titleLabel={{i18n "admin.title"}} /></template>
    );
    assert
      .dom(".d-page-subheader__title")
      .exists()
      .hasText(i18n("admin.title"));
  });

  test("no title row without a title or actions", async function (assert) {
    await render(
      <template><DPageSubheader @descriptionLabel="Text" /></template>
    );

    assert.dom(".d-page-subheader__title-row").doesNotExist();
    assert.dom(".d-page-subheader__description").hasText("Text");
  });

  test("actions without a title", async function (assert) {
    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Primary @translatedLabel="Add" />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader__title").doesNotExist();
    assert.dom(".d-page-subheader__title-row .btn-primary").hasText("Add");
  });

  test("@hideActions keeps the title", async function (assert) {
    await render(
      <template>
        <DPageSubheader @hideActions={{true}} @titleLabel="Title">
          <:actions as |actions|>
            <actions.Primary @translatedLabel="Add" />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader__title").hasText("Title");
    assert.dom(".d-page-subheader__actions").doesNotExist();
  });

  test("renders nothing with only hidden actions", async function (assert) {
    await render(
      <template>
        <DPageSubheader @hideActions={{true}}>
          <:actions as |actions|>
            <actions.Primary @translatedLabel="Add" />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader").doesNotExist();
  });

  test("the title is an h2 by default", async function (assert) {
    await render(<template><DPageSubheader @titleLabel="Title" /></template>);

    assert.dom("h2.d-page-subheader__title").exists();
  });

  test("@titleHeadingLevel picks the heading element", async function (assert) {
    await render(
      <template>
        <DPageSubheader @titleHeadingLevel={{3}} @titleLabel="Title" />
      </template>
    );

    assert.dom("h3.d-page-subheader__title").exists();
    assert
      .dom("h2.d-page-subheader__title")
      .doesNotExist("it does not also render the default level");
  });

  test("a null @titleHeadingLevel falls back to h2", async function (assert) {
    await render(
      <template>
        <DPageSubheader @titleHeadingLevel={{null}} @titleLabel="Title" />
      </template>
    );

    assert.dom("h2.d-page-subheader__title").exists();
  });

  // One test per value: after a render error the app refuses to render again.
  for (const level of [0, 7, -1, 2.5, "3", NaN]) {
    const label = typeof level === "string" ? `"${level}"` : String(level);

    test(`@titleHeadingLevel rejects ${label}`, async function (assert) {
      let raised;
      setupOnerror((error) => (raised = error));

      try {
        await render(
          <template>
            <DPageSubheader @titleHeadingLevel={{level}} @titleLabel="Title" />
          </template>
        );
      } finally {
        resetOnerror();
      }

      assert.true(/must be 1-6/.test(raised?.message));
    });
  }

  test("the title keeps its subheader styling at any heading level", async function (assert) {
    await render(
      <template>
        <DPageSubheader @titleLabel="Default" />
        <DPageSubheader @titleHeadingLevel={{3}} @titleLabel="Nested" />
      </template>
    );

    const h2 = getComputedStyle(find("h2.d-page-subheader__title"));
    const h3 = getComputedStyle(find("h3.d-page-subheader__title"));

    // Pins the stylesheet as loaded: without it both titles would match at
    // browser defaults and the comparisons below would pass vacuously.
    assert.strictEqual(h2.marginBottom, "0px");
    assert.strictEqual(h3.marginBottom, h2.marginBottom, "same margin");
    assert.strictEqual(h3.fontSize, h2.fontSize, "same font size");
  });

  test("the title updates in place and survives level changes", async function (assert) {
    const headingLevel = tracked(2);
    const title = tracked("First");

    await render(
      <template>
        <DPageSubheader
          @titleHeadingLevel={{headingLevel.value}}
          @titleLabel={{title.value}}
          @titleUrl="#target"
        />
      </template>
    );

    const heading = find("h2.d-page-subheader__title");
    const link = find(".d-page-subheader__title-link");

    assert
      .dom(heading)
      .doesNotHaveClass("ember-view", "renders no classic component wrapper");

    title.value = "Second";
    await rerender();

    assert.strictEqual(
      find("h2.d-page-subheader__title"),
      heading,
      "keeps the heading node"
    );
    assert.strictEqual(
      find(".d-page-subheader__title-link"),
      link,
      "keeps the link node"
    );
    assert.dom(link).hasText("Second");

    for (const level of [1, 3, 4, 5, 6, 2]) {
      headingLevel.value = level;
      await rerender();

      assert.dom(`h${level}.d-page-subheader__title`).exists({ count: 1 });
      assert
        .dom(".d-page-subheader__title-link")
        .hasAttribute("href", "#target", `keeps the link at h${level}`);
    }
  });

  test("no @descriptionLabel", async function (assert) {
    await render(<template><DPageSubheader /></template>);
    assert.dom(".d-page-subheader__description").doesNotExist();
  });

  test("@descriptionLabel", async function (assert) {
    await render(
      <template>
        <DPageSubheader @descriptionLabel={{i18n "admin.badges.description"}} />
      </template>
    );
    assert
      .dom(".d-page-subheader__description")
      .exists()
      .hasText(i18n("admin.badges.description"));
  });

  test("no @learnMoreUrl", async function (assert) {
    await render(<template><DPageSubheader /></template>);
    assert.dom(".d-page-subheader__learn-more").doesNotExist();
  });

  test("@learnMoreUrl", async function (assert) {
    await render(
      <template>
        <DPageSubheader
          @descriptionLabel={{i18n "admin.badges.description"}}
          @learnMoreUrl="https://meta.discourse.org/t/96331"
        />
      </template>
    );
    assert.dom(".d-page-subheader__learn-more").exists();
    assert
      .dom(".d-page-subheader__learn-more a")
      .hasText("Learn more…")
      .hasAttribute("href", "https://meta.discourse.org/t/96331");
  });

  test("renders all types of action buttons in yielded <:actions>", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Primary
              class="new-badge"
              @icon="plus"
              @label="admin.badges.new"
              @route="adminBadges.show"
              @routeModels="new"
            />

            <actions.Default
              class="award-badge"
              @icon="upload"
              @label="admin.badges.mass_award.title"
              @route="adminBadges.award"
              @routeModels="new"
            />

            <actions.Danger
              class="edit-groupings-btn"
              @action={{someAction}}
              @icon="gear"
              @label="admin.badges.group_settings"
              @title="admin.badges.group_settings"
            />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert
      .dom(
        ".d-page-subheader__actions .d-page-action-button.new-badge.btn.btn-small.btn-primary"
      )
      .exists();
    assert
      .dom(
        ".d-page-subheader__actions .d-page-action-button.award-badge.btn.btn-small.btn-default"
      )
      .exists();
    assert
      .dom(
        ".d-page-subheader__actions .d-page-action-button.edit-groupings-btn.btn.btn-small.btn-danger"
      )
      .exists();

    await click(".edit-groupings-btn");
    assert.true(actionCalled);
  });

  test("more actions are in a menu before the others", async function (assert) {
    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Primary class="add" @translatedLabel="Add" />
          </:actions>
          <:moreActions as |actions|>
            <actions.Danger class="clear-all" @translatedLabel="Clear all" />
          </:moreActions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-actions__more + .add").exists();
    assert.dom(".clear-all").doesNotExist();

    await click(".d-page-actions__more");
    assert.dom(".dropdown-menu .clear-all").exists();
  });

  test("@hideMoreActions hides the menu", async function (assert) {
    await render(
      <template>
        <DPageSubheader @hideMoreActions={{true}}>
          <:actions as |actions|>
            <actions.Primary class="add" @translatedLabel="Add" />
          </:actions>
          <:moreActions></:moreActions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader__actions .add").exists();
    assert.dom(".d-page-actions__more").doesNotExist();
  });

  test("a page header takes the actions unless they stay in place", async function (assert) {
    const service = this.owner.lookup("service:page-header-actions");

    await render(
      <template>
        <div class="header"></div>
        <DPageSubheader @descriptionLabel="About">
          <:actions as |actions|>
            <actions.Primary class="add" @translatedLabel="Add" />
          </:actions>
        </DPageSubheader>
        <DPageSubheader @actionsInPlace={{true}}>
          <:actions as |actions|>
            <actions.Default class="view" @translatedLabel="View" />
          </:actions>
        </DPageSubheader>
      </template>
    );
    service.slot = find(".header");
    await settled();

    assert.dom(".header .add").exists();
    assert.dom(".add").exists({ count: 1 });
    assert.dom(".d-page-subheader__description").hasText("About");
    assert.dom(".d-page-subheader .view").exists();

    service.slot = null;
    await settled();
    assert.dom(".d-page-subheader .add").exists();
  });
});

module("Integration | ui-kit | DPageSubheader | Mobile", function (hooks) {
  hooks.beforeEach(function () {
    forceMobile();
  });

  setupRenderingTest(hooks);

  test("action buttons become a dropdown on mobile", async function (assert) {
    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Primary
              class="new-badge"
              @icon="plus"
              @label="admin.badges.new"
              @route="adminBadges.show"
              @routeModels="new"
            />

            <actions.Default
              class="award-badge"
              @icon="upload"
              @label="admin.badges.mass_award.title"
              @route="adminBadges.award"
              @routeModels="new"
            />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert
      .dom(
        ".d-page-subheader .fk-d-menu__trigger.d-page-subheader-mobile-actions-trigger"
      )
      .exists();

    await click(".d-page-subheader-mobile-actions-trigger");

    assert
      .dom(".dropdown-menu.d-page-subheader__mobile-actions .new-badge")
      .exists();
  });

  test("@mobile keeps the buttons", async function (assert) {
    await render(
      <template>
        <DPageSubheader @mobile="buttons">
          <:actions as |actions|>
            <actions.Default class="edit" @label="admin.badges.edit" />
            <actions.Primary class="add" @label="admin.badges.new" />
          </:actions>
          <:moreActions as |actions|>
            <actions.Default class="export" @label="admin.badges.new" />
          </:moreActions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader-mobile-actions-trigger").doesNotExist();
    assert.dom(".d-page-subheader__actions .edit").exists();
    assert.dom(".d-page-subheader__actions .add").exists();
    assert.dom(".export").doesNotExist("the others stay in their menu");
  });

  test("the mobile menu closes before its action runs", async function (assert) {
    const run = () =>
      assert.step(
        find(".d-page-subheader__mobile-actions") ? "open" : "closed"
      );

    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Default @action={{run}} @translatedLabel="Test" />
            <actions.Danger
              class="clear-all"
              @action={{run}}
              @translatedLabel="Clear all"
            />
          </:actions>
        </DPageSubheader>
      </template>
    );
    await click(".d-page-subheader-mobile-actions-trigger");
    await click(".clear-all");

    assert.verifySteps(["closed"]);
    assert.dom(".d-page-subheader-mobile-actions-trigger").isFocused();
  });

  test("the mobile menu ends with the more actions", async function (assert) {
    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Primary @translatedLabel="Add" />
          </:actions>
          <:moreActions as |actions|>
            <actions.Danger @translatedLabel="Clear all" />
          </:moreActions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-actions__more").doesNotExist("there's one menu");
    await click(".d-page-subheader-mobile-actions-trigger");
    assert
      .dom(".d-page-subheader__mobile-actions .dropdown-menu__item")
      .exists({ count: 2 });
    assert
      .dom(".d-page-subheader__mobile-actions .dropdown-menu__item:last-child")
      .hasText("Clear all");
  });

  test("a single action stays a button on mobile", async function (assert) {
    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Primary class="new-badge" @label="admin.badges.new" />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader-mobile-actions-trigger").doesNotExist();
    assert
      .dom(".d-page-subheader__actions .new-badge")
      .hasText(i18n("admin.badges.new"));
  });

  test("a second action that comes later makes it a menu", async function (assert) {
    const loaded = tracked(false);

    await render(
      <template>
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Default class="import" @translatedLabel="Import" />
            {{#if loaded.value}}
              <actions.Primary class="add" @translatedLabel="Add" />
            {{/if}}
          </:actions>
        </DPageSubheader>
      </template>
    );
    assert.dom(".d-page-subheader__actions .import").exists();

    loaded.value = true;
    await settled();
    await click(".d-page-subheader-mobile-actions-trigger");
    assert.dom(".d-page-subheader__mobile-actions .add").exists();
  });

  test("@hideActions skips the dropdown", async function (assert) {
    await render(
      <template>
        <DPageSubheader @hideActions={{true}} @titleLabel="Title">
          <:actions as |actions|>
            <actions.Primary @translatedLabel="Add" />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader-mobile-actions-trigger").doesNotExist();
  });
});
