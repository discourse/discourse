import { cached } from "@glimmer/tracking";
import { getOwner, setOwner } from "@ember/owner";
import { service } from "@ember/service";
import AboutSectionLink from "discourse/lib/sidebar/common/community-section/about-section-link";
import BadgesSectionLink from "discourse/lib/sidebar/common/community-section/badges-section-link";
import EverythingSectionLink from "discourse/lib/sidebar/common/community-section/everything-section-link";
import FAQSectionLink from "discourse/lib/sidebar/common/community-section/faq-section-link";
import FilterSectionLink from "discourse/lib/sidebar/common/community-section/filter-section-link";
import GroupsSectionLink from "discourse/lib/sidebar/common/community-section/groups-section-link";
import UsersSectionLink from "discourse/lib/sidebar/common/community-section/users-section-link";
import {
  customSectionLinks,
  secondaryCustomSectionLinks,
} from "discourse/lib/sidebar/custom-community-section-links";
import { MAIN_PANEL } from "discourse/lib/sidebar/panels";
import SectionLink from "discourse/lib/sidebar/section-link";
import AdminSectionLink from "discourse/lib/sidebar/user/community-section/admin-section-link";
import InviteSectionLink from "discourse/lib/sidebar/user/community-section/invite-section-link";
import MyMessagesSectionLink from "discourse/lib/sidebar/user/community-section/my-messages-section-link";
import MyPostsSectionLink from "discourse/lib/sidebar/user/community-section/my-posts-section-link";
import ReviewSectionLink from "discourse/lib/sidebar/user/community-section/review-section-link";
import { i18n } from "discourse-i18n";

const SPECIAL_LINKS_MAP = {
  "/latest": EverythingSectionLink,
  "/about": AboutSectionLink,
  "/u": UsersSectionLink,
  "/faq": FAQSectionLink,
  "/my/activity": MyPostsSectionLink,
  "/my/messages": MyMessagesSectionLink,
  "/review": ReviewSectionLink,
  "/badges": BadgesSectionLink,
  "/filter": FilterSectionLink,
  "/admin": AdminSectionLink,
  "/g": GroupsSectionLink,
  "/new-invite": InviteSectionLink,
};

export default class CommunitySection {
  @service commandCenter;
  @service currentUser;
  @service mobileTabBar;
  @service router;
  @service siteSettings;
  @service topicTrackingState;

  hideSectionHeader = true;

  #primaryLinks;
  #secondaryLinks;

  constructor({ section, owner }) {
    setOwner(this, owner);

    this.section = section;
    this.slug = section.slug;

    this.callbackId = this.topicTrackingState?.onStateChange(() => {
      this.#primaryLinks.forEach((link) => {
        if (link.shouldDisplay && link.onTopicTrackingStateChange) {
          link.onTopicTrackingStateChange();
        }
      });
    });

    this.apiPrimaryLinks = customSectionLinks.map((link) =>
      this.#initializeSectionLink(link, { inMoreDrawer: false })
    );

    this.apiSecondaryLinks = secondaryCustomSectionLinks.map((link) =>
      this.#initializeSectionLink(link, { inMoreDrawer: true })
    );

    this.#primaryLinks = this.section.links
      .reduce((filtered, link) => {
        if (link.segment === "primary") {
          const generatedLink = this.#generateLink(link);

          if (generatedLink) {
            filtered.push(generatedLink);
          }
        }

        return filtered;
      }, [])
      .concat(this.apiPrimaryLinks);

    this.#secondaryLinks = this.section.links
      .reduce((filtered, link) => {
        if (link.segment === "secondary") {
          const generatedLink = this.#generateLink(link, true);

          if (generatedLink) {
            filtered.push(generatedLink);
          }
        }

        return filtered;
      }, [])
      .concat(this.apiSecondaryLinks);
  }

  @cached
  get links() {
    return this.#primaryLinks.filter(
      (link) => link.shouldDisplay && !this.#heldByTabBar(link)
    );
  }

  @cached
  get moreLinks() {
    return this.#secondaryLinks.filter(
      (link) => link.shouldDisplay && !this.#heldByTabBar(link)
    );
  }

  get moreSectionButtons() {
    const buttons = [];

    if (
      this.siteSettings.enable_command_center &&
      (this.currentUser || !this.siteSettings.login_required)
    ) {
      buttons.push({
        name: "command-center",
        text: i18n("command_center.modal_title"),
        icon: "magnifying-glass",
        shortcut: "mod+k",
        action: () => this.commandCenter.open(),
      });
    }

    return buttons;
  }

  teardown() {
    if (this.callbackId) {
      this.topicTrackingState.offStateChange(this.callbackId);
    }

    [...this.#primaryLinks, ...this.#secondaryLinks].forEach((sectionLink) => {
      sectionLink.teardown?.();
    });
  }

  // The tab bar's own tabs already lead to topics and to other sections
  #heldByTabBar(link) {
    if (!this.mobileTabBar.enabled) {
      return false;
    }

    if (link instanceof EverythingSectionLink) {
      return this.mobileTabBar.hasTab(MAIN_PANEL);
    }

    return this.mobileTabBar.leadsToSectionTab(link);
  }

  #generateLink(link, inMoreDrawer = false) {
    const sectionLinkClass = SPECIAL_LINKS_MAP[link.value];

    if (sectionLinkClass) {
      return this.#initializeSectionLink(
        sectionLinkClass,
        inMoreDrawer,
        link.name,
        link.icon
      );
    } else {
      return new SectionLink(link, this, this.router);
    }
  }

  #initializeSectionLink(
    sectionLinkClass,
    inMoreDrawer,
    overriddenName,
    overriddenIcon
  ) {
    if (this.router.isDestroying) {
      return;
    }
    return new sectionLinkClass(getOwner(this), {
      inMoreDrawer,
      overriddenName,
      overriddenIcon,
    });
  }
}
