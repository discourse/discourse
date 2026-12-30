import { cached, tracked } from "@glimmer/tracking";
import { waitForPromise } from "@ember/test-waiters";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
import { setAdminIaRouter } from "discourse/lib/admin-ia-routes";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import getURL from "discourse/lib/get-url";
import { wantsNewWindow } from "discourse/lib/intercept-click";
import { newNavigationSections } from "discourse/lib/sidebar/admin-new-navigation";
import BaseCustomSidebarPanel from "discourse/lib/sidebar/base-custom-sidebar-panel";
import BaseCustomSidebarSection from "discourse/lib/sidebar/base-custom-sidebar-section";
import BaseCustomSidebarSectionLink from "discourse/lib/sidebar/base-custom-sidebar-section-link";
import { getReviewBadgeText } from "discourse/lib/sidebar/helpers/review-badge-helper";
import { ADMIN_PANEL } from "discourse/lib/sidebar/panels";
import I18n, { i18n } from "discourse-i18n";

let additionalAdminSidebarSectionLinks = {};

// Section headers can only render links, so anything that is an action rather
// than a destination is resolved here by the id the nav map declares.
const SECTION_HEADER_ACTIONS = {
  add_favorite_page: {
    available: ({ currentUser }) => currentUser?.staff,
    // the IA registry is admin-only, so it stays out of the main bundle
    action: async ({ adminFeaturesFavorites, router }) => {
      const { currentAdminPage } = await waitForPromise(
        import("discourse/admin/lib/admin-ia-page")
      );
      return adminFeaturesFavorites.add(await currentAdminPage(router));
    },
  },
  design_wizard: {
    available: ({ currentUser }) => currentUser?.can_run_design_wizard,
    action: ({ designWizard, router }) =>
      designWizard.launch({ returnUrl: router.currentURL }),
  },
};

// What's new and Upcoming changes have no sidebar link: staff see them on
// Home.
const UPDATES_LINKS = ["admin_ia_home"];

// For testing.
export function clearAdditionalAdminSidebarSectionLinks() {
  additionalAdminSidebarSectionLinks = {};
}

export function getAdditionalAdminSidebarSectionLinks() {
  return additionalAdminSidebarSectionLinks;
}

class SidebarAdminSectionLink extends BaseCustomSidebarSectionLink {
  constructor({
    adminSidebarNavLink,
    adminSidebarStateManager,
    router,
    currentUser,
  }) {
    super(...arguments);
    this.router = router;
    this.currentUser = currentUser;
    this.adminSidebarNavLink = adminSidebarNavLink;
    this.adminSidebarStateManager = adminSidebarStateManager;
  }

  get name() {
    return this.adminSidebarNavLink.name;
  }

  get classNames() {
    return "admin-sidebar-nav-link";
  }

  get route() {
    return this.adminSidebarNavLink.route;
  }

  get href() {
    if (this.adminSidebarNavLink.href) {
      return getURL(this.adminSidebarNavLink.href);
    }
  }

  get query() {
    return this.adminSidebarNavLink.query;
  }

  get models() {
    return this.adminSidebarNavLink.routeModels;
  }

  get text() {
    return this.adminSidebarNavLink.label
      ? i18n(this.adminSidebarNavLink.label, {
          translatedFallback: this.adminSidebarNavLink.text,
        })
      : this.adminSidebarNavLink.text;
  }

  get prefixType() {
    return this.adminSidebarNavLink.icon ? "icon" : null;
  }

  get prefixValue() {
    return this.adminSidebarNavLink.icon;
  }

  get title() {
    return this.adminSidebarNavLink.title ?? this.adminSidebarNavLink.text;
  }

  get currentWhen() {
    if (typeof this.adminSidebarNavLink.currentWhen === "function") {
      return this.adminSidebarNavLink.currentWhen();
    }
    if (this.adminSidebarNavLink.currentWhen) {
      return this.adminSidebarNavLink.currentWhen;
    }
  }

  get keywords() {
    return (
      this.adminSidebarStateManager.keywords[this.adminSidebarNavLink.name] || {
        navigation: [],
      }
    );
  }

  get badgeText() {
    if (
      this.adminSidebarNavLink.name === "admin_review" ||
      this.adminSidebarNavLink.reviewCount
    ) {
      return getReviewBadgeText(this.currentUser);
    }
  }

  get suffixType() {
    if (this.#hasUnseenFeatures || this.#hasNewUpcomingChanges) {
      return "icon";
    }
  }

  get suffixValue() {
    if (this.#hasUnseenFeatures || this.#hasNewUpcomingChanges) {
      return "circle";
    }
  }

  get suffixCSSClass() {
    if (this.#hasUnseenFeatures || this.#hasNewUpcomingChanges) {
      return "admin-sidebar-nav-link__dot";
    }
  }

  get hoverType() {
    return this.adminSidebarNavLink.hoverType;
  }

  get hoverValue() {
    return this.adminSidebarNavLink.hoverValue;
  }

  get hoverTitle() {
    return this.adminSidebarNavLink.hoverTitle;
  }

  get hoverAction() {
    return this.adminSidebarNavLink.hoverAction;
  }

  get #hasUnseenFeatures() {
    return (
      UPDATES_LINKS.includes(this.adminSidebarNavLink.name) &&
      this.currentUser.hasUnseenFeatures
    );
  }

  get #hasNewUpcomingChanges() {
    return (
      UPDATES_LINKS.includes(this.adminSidebarNavLink.name) &&
      this.currentUser.hasNewUpcomingChanges
    );
  }
}

function defineAdminSection(
  adminNavSectionData,
  adminSidebarStateManager,
  router,
  currentUser,
  headerActionContext,
  adminSidebarGroups
) {
  const AdminNavSection = class extends BaseCustomSidebarSection {
    moveLink = (...args) => this.adminNavSectionData.onLinkMove?.(...args);

    dropLink = (...args) => this.adminNavSectionData.onLinkDrop?.(...args);

    constructor() {
      super(...arguments);
      this.adminNavSectionData = adminNavSectionData;
      this.hideSectionHeader = adminNavSectionData.hideSectionHeader;
      this.adminSidebarStateManager = adminSidebarStateManager;
    }

    get sectionLinks() {
      return this.adminNavSectionData.links;
    }

    get name() {
      return `${ADMIN_PANEL}-${this.adminNavSectionData.name}`;
    }

    get title() {
      return this.adminNavSectionData.text;
    }

    get text() {
      return this.adminNavSectionData.label
        ? i18n(this.adminNavSectionData.label)
        : this.adminNavSectionData.text;
    }

    get links() {
      return this.sectionLinks.map(
        (sectionLinkData) =>
          new SidebarAdminSectionLink({
            adminSidebarNavLink: sectionLinkData,
            adminSidebarStateManager: this.adminSidebarStateManager,
            router,
            currentUser,
          })
      );
    }

    // A heading's groups (Site details, Appearance), each a section of its own
    get items() {
      const links = this.links.map((link) => ({ type: "link", link }));
      const groups = (this.adminNavSectionData.groups ?? []).map((group) => ({
        type: "section",
        section: defineAdminSection(
          group,
          this.adminSidebarStateManager,
          router,
          currentUser,
          headerActionContext,
          adminSidebarGroups
        ),
      }));
      return [...links, ...groups];
    }

    get collapsable() {
      return Boolean(this.adminNavSectionData.href);
    }

    get expanded() {
      return this.collapsable
        ? adminSidebarGroups.open === this.adminNavSectionData.name
        : undefined;
    }

    get toggleExpanded() {
      return this.collapsable
        ? () => adminSidebarGroups.toggle(this.adminNavSectionData.name)
        : undefined;
    }

    get onHeaderClick() {
      return this.collapsable
        ? (event) => {
            if (!wantsNewWindow(event)) {
              adminSidebarGroups.open = this.adminNavSectionData.name;
            }
          }
        : undefined;
    }

    get headerHref() {
      const { href } = this.adminNavSectionData;
      return href && getURL(href);
    }

    get headerLinkName() {
      return this.adminNavSectionData.linkName;
    }

    get headerActive() {
      return this.adminNavSectionData.active?.();
    }

    get headerCurrent() {
      return this.adminNavSectionData.current?.();
    }

    get displaySection() {
      return true;
    }

    get emptyStateComponent() {
      return this.adminNavSectionData.emptyStateComponent;
    }

    get linkDropEnabled() {
      return Boolean(this.adminNavSectionData.onLinkMove);
    }

    get actionsIcon() {
      return this.#headerActions.length > 1
        ? "ellipsis-vertical"
        : this.#headerActions[0]?.icon;
    }

    @cached
    get actions() {
      return this.#headerActions.map((headerAction) => ({
        id: headerAction.id,
        title: i18n(headerAction.label),
        action: () =>
          SECTION_HEADER_ACTIONS[headerAction.id].action(headerActionContext),
      }));
    }

    // a header action is how its section's own feature is reached, so unlike
    // the personal sidebar's editing controls it cannot wait for a hover
    get persistentActions() {
      return this.#headerActions.length > 0;
    }

    get #headerActions() {
      return (this.adminNavSectionData.headerActions ?? []).filter(
        (headerAction) =>
          SECTION_HEADER_ACTIONS[headerAction.id]?.available(
            headerActionContext
          )
      );
    }
  };

  return AdminNavSection;
}

// This is used for a plugin API.
export function addAdminSidebarSectionLink(sectionName, link) {
  if (!additionalAdminSidebarSectionLinks.hasOwnProperty(sectionName)) {
    additionalAdminSidebarSectionLinks[sectionName] = [];
  }

  // make the name extra-unique
  link.name = `admin_additional_${sectionName}_${link.name}`;

  if (!link.href && !link.route) {
    // eslint-disable-next-line no-console
    console.debug(
      "[AdminSidebar]",
      `Custom link ${sectionName}_${link.name} must have either href or route`
    );
    return;
  }

  if (!link.label && !link.text) {
    // eslint-disable-next-line no-console
    console.debug(
      "[AdminSidebar]",
      `Custom link ${sectionName}_${link.name} must have either label (which is an I18n key) or text`
    );
    return;
  }

  // label must be valid, don't want broken [XYZ translation missing]
  if (
    link.label &&
    i18n(link.label) === I18n.missingTranslation(link.label, null, {})
  ) {
    // eslint-disable-next-line no-console
    console.debug(
      "[AdminSidebar]",
      `Custom link ${sectionName}_${link.name} must have a valid I18n label, got ${link.label}`
    );
    return;
  }

  additionalAdminSidebarSectionLinks[sectionName].push(link);
}

export default class AdminSidebarPanel extends BaseCustomSidebarPanel {
  // Sections plugins add with addSidebarSection; they outlive navSections'
  // recomputes.
  @tracked pluginSections = [];

  key = ADMIN_PANEL;
  hidden = true;
  displayHeader = true;
  canToggleAllSections = false;
  expandActiveSection = true;
  scrollActiveLinkIntoView = true;

  /** @returns {BaseCustomSidebarSection[]} */
  get sections() {
    return [...this.navSections, ...this.pluginSections];
  }

  // addSidebarSection and resetPanelSections assign the whole list.
  set sections(value) {
    this.pluginSections = value.filter(
      (section) => !this.navSections.includes(section)
    );
  }

  get mobileTab() {
    const currentUser = getOwnerWithFallback(this).lookup(
      "service:current-user"
    );

    if (!currentUser?.staff) {
      return null;
    }

    return {
      label: i18n("admin_title"),
      icon: "wrench",
      url: "/admin/menu",
      ownsRoute: (routeInfo) => routeInfo.name.startsWith("admin"),
      isNestedRoute: (routeInfo) => routeInfo.name !== "adminMenu",
    };
  }

  /** @returns {BaseCustomSidebarSection[]} */
  @cached
  get navSections() {
    const owner = getOwnerWithFallback(this);
    const currentUser = owner.lookup("service:current-user");
    const router = owner.lookup("service:router");
    const designWizard = owner.lookup("service:design-wizard");
    const adminFeaturesFavorites = owner.lookup(
      "service:admin-features-favorites"
    );

    const adminSidebarGroups = owner.lookup("service:admin-sidebar-groups");

    this.adminSidebarStateManager = owner.lookup(
      "service:admin-sidebar-state-manager"
    );

    if (!currentUser?.staff) {
      return [];
    }

    // Shown outside /admin too; the sections recompute when the data lands.
    loadAdminFeatureData().catch(() => {});

    setAdminIaRouter(router);
    return newNavigationSections({
      router,
      moderator: !currentUser.admin,
      favorites: adminFeaturesFavorites,
    }).map((section) =>
      defineAdminSection(
        section,
        this.adminSidebarStateManager,
        router,
        currentUser,
        { adminFeaturesFavorites, currentUser, designWizard, router },
        adminSidebarGroups
      )
    );
  }
}
