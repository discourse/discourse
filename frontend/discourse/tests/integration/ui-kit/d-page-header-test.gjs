import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

const DPageHeaderActionsTestComponent = <template>
  <div class="d-page-header-actions-test-component">
    <@actions.Default
      class="award-badge"
      @icon="upload"
      @label="admin.badges.mass_award.title"
      @route="adminBadges.award"
      @routeModels="new"
    />
  </div>
</template>;

module("Integration | ui-kit | DPageHeader", function (hooks) {
  setupRenderingTest(hooks);

  test("no @titleLabel", async function (assert) {
    await render(<template><DPageHeader /></template>);
    assert.dom(".d-page-header__title").doesNotExist();
  });

  test("@titleLabel", async function (assert) {
    await render(
      <template><DPageHeader @titleLabel={{i18n "admin.title"}} /></template>
    );
    assert.dom(".d-page-header__title").exists().hasText(i18n("admin.title"));
  });

  test("@shouldDisplay", async function (assert) {
    await render(
      <template>
        <DPageHeader @shouldDisplay={{false}} @titleLabel="Wow so cool" />
      </template>
    );
    assert.dom(".d-page-header").doesNotExist();
  });

  test("hides on admin new and edit pages as the route changes", async function (assert) {
    const router = this.owner.lookup("service:router");
    const currentPath = sinon
      .stub(router._router, "currentPath")
      .value("admin.badges.index");

    // Other listeners skip an aborted transition, so only the header reacts.
    const transition = { isAborted: true };

    await render(<template><DPageHeader @titleLabel="Badges" /></template>);

    assert.dom(".d-page-header").exists("it shows on an admin index page");

    currentPath.value("admin.badges.new");
    router.trigger("routeDidChange", transition);
    await settled();

    assert.dom(".d-page-header").doesNotExist("it hides on an admin new page");

    currentPath.value("discovery.latest");
    router.trigger("routeDidChange", transition);
    await settled();

    assert.dom(".d-page-header").exists("it shows again outside admin");
  });

  test("renders base breadcrumbs and yielded <:breadcrumbs>", async function (assert) {
    await render(
      <template>
        <DPageHeader @titleLabel={{i18n "admin.titile"}}>
          <:breadcrumbs>
            <DBreadcrumbsItem
              @label={{i18n "admin.badges.title"}}
              @path="/admin/badges"
            />
          </:breadcrumbs>
        </DPageHeader>
      </template>
    );

    assert
      .dom(".d-page-header__breadcrumbs .d-breadcrumbs__item")
      .exists({ count: 1 });
    assert
      .dom(".d-page-header__breadcrumbs .d-breadcrumbs__item:last-child")
      .hasText(i18n("admin.badges.title"));
  });

  test("no @descriptionLabel", async function (assert) {
    await render(<template><DPageHeader /></template>);
    assert.dom(".d-page-header__description").doesNotExist();
  });

  test("@descriptionLabel", async function (assert) {
    await render(
      <template>
        <DPageHeader @descriptionLabel={{i18n "admin.badges.description"}} />
      </template>
    );
    assert
      .dom(".d-page-header__description")
      .exists()
      .hasText(i18n("admin.badges.description"));
  });

  test("no @learnMoreUrl", async function (assert) {
    await render(<template><DPageHeader /></template>);
    assert.dom(".d-page-header__learn-more").doesNotExist();
  });

  test("@learnMoreUrl", async function (assert) {
    await render(
      <template>
        <DPageHeader
          @descriptionLabel={{i18n "admin.badges.description"}}
          @learnMoreUrl="https://meta.discourse.org/t/96331"
        />
      </template>
    );
    assert.dom(".d-page-header__learn-more").exists();
    assert
      .dom(".d-page-header__learn-more a")
      .hasText("Learn more…")
      .hasAttribute("href", "https://meta.discourse.org/t/96331");
  });

  test("renders nav tabs in yielded <:tabs>", async function (assert) {
    await render(
      <template>
        <DPageHeader>
          <:tabs>
            <DNavItem
              class="d-backups-tabs__settings"
              @label="settings"
              @route="admin.backups.settings"
            />
          </:tabs>
        </DPageHeader>
      </template>
    );
    assert
      .dom(".d-nav-submenu__tabs .d-backups-tabs__settings")
      .exists()
      .hasText(i18n("settings"));
  });

  test("renders all types of action buttons in yielded <:actions>", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DPageHeader>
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
        </DPageHeader>
      </template>
    );

    assert
      .dom(
        ".d-page-header__actions .d-page-action-button.new-badge.btn.btn-small.btn-primary"
      )
      .exists();
    assert
      .dom(
        ".d-page-header__actions .d-page-action-button.award-badge.btn.btn-small.btn-default"
      )
      .exists();
    assert
      .dom(
        ".d-page-header__actions .d-page-action-button.edit-groupings-btn.btn.btn-small.btn-danger"
      )
      .exists();

    await click(".edit-groupings-btn");
    assert.true(actionCalled);
  });
  test("renders disabled action buttons in yielded <:actions>", async function (assert) {
    await render(
      <template>
        <DPageHeader>
          <:actions as |actions|>
            <actions.Primary
              class="new-badge"
              @disabled={{true}}
              @icon="plus"
              @label="admin.badges.new"
              @route="adminBadges.show"
              @routeModels="new"
            />
          </:actions>
        </DPageHeader>
      </template>
    );

    assert
      .dom(
        ".d-page-header__actions .d-page-action-button.new-badge.btn.btn-small.btn-primary"
      )
      .hasAttribute("disabled");
  });

  test("@headerActionComponent is rendered with actions arg", async function (assert) {
    await render(
      <template>
        <DPageHeader
          @headerActionComponent={{DPageHeaderActionsTestComponent}}
        />
      </template>
    );

    assert.dom(".d-page-header-actions-test-component .award-badge").exists();
  });
});

module("Integration | ui-kit | DPageHeader | Mobile", function (hooks) {
  hooks.beforeEach(function () {
    forceMobile();
  });

  setupRenderingTest(hooks);

  test("action buttons become a dropdown on mobile", async function (assert) {
    await render(
      <template>
        <DPageHeader>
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
        </DPageHeader>
      </template>
    );

    assert
      .dom(
        ".d-page-header__actions .fk-d-menu__trigger.d-page-header-mobile-actions-trigger"
      )
      .exists();

    await click(".d-page-header-mobile-actions-trigger");

    assert
      .dom(".dropdown-menu.d-page-header__mobile-actions .new-badge")
      .exists();
  });

  test("@iconActionsOnMobile shows icons instead of a dropdown", async function (assert) {
    await render(
      <template>
        <DPageHeader @iconActionsOnMobile={{true}}>
          <:actions as |actions|>
            <actions.Default class="star" @icon="far-star" @label="yes_value" />
            <actions.Default class="no-icon" @label="no_value" />
          </:actions>
        </DPageHeader>
      </template>
    );

    assert.dom(".d-page-header-mobile-actions-trigger").doesNotExist();
    assert
      .dom(".d-page-header__actions .star")
      .doesNotIncludeText(i18n("yes_value"))
      .hasAria("label", i18n("yes_value"));
    assert.dom(".d-page-header__actions .no-icon").hasText(i18n("no_value"));
  });
});
