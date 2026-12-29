import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import BlockOutlet from "discourse/blocks/block-outlet";
import ApiSections from "../api-sections";
import CategoriesSection from "./categories-section";
import CustomSections from "./custom-sections";
import TagsSection from "./tags-section";

export default class SidebarUserSections extends Component {
  @service currentUser;
<<<<<<< refs/backport/target
=======
  @service dialog;
  @service modal;

  /** Whether the new-section drop zone is on screen. */
  @tracked zoneRevealed = false;

  /** Whether the zone can take a drop yet. See `ZONE_ARM_DELAY`. */
  @tracked zoneArmed = false;

  /** Whether the dragged link is over the zone. */
  @tracked zoneHovered = false;

  #armTimer = null;

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#armTimer);
  }

  get mainPanel() {
    return this.sidebarState.panels.find((panel) => panel.key === MAIN_PANEL);
  }

  /**
   * Arms the reveal dwell: only where link drop is enabled at all, and only
   * for a drag that declares a real URL. A drag carrying only text may well
   * turn out to hold nothing droppable.
   */
  @action
  canDwellForNewSection({ source }) {
    if (!this.args.enableLinkDrop) {
      return false;
    }
    if (source.type === "sidebar-link") {
      return true;
    }
    const payload = webLinkPayload(source);
    return payload.containsURLs() && !payload.containsFiles();
  }

  @action
  revealZone() {
    this.zoneRevealed = true;
    this.#armTimer = discourseLater(() => {
      this.zoneArmed = true;
    }, ZONE_ARM_DELAY);
  }

  /**
   * Hides the zone for every way the dwell ends: the drop, if there was one,
   * has already been dispatched to its target by the time the dwell monitor
   * reports the drag over.
   */
  @action
  hideZone() {
    cancel(this.#armTimer);
    this.#armTimer = null;
    this.zoneRevealed = false;
    this.zoneArmed = false;
    this.zoneHovered = false;
  }

  @action
  trackZoneHover() {
    this.zoneHovered = true;
  }

  @action
  clearZoneHover() {
    this.zoneHovered = false;
  }

  /**
   * Files are their own drag with their own destinations, and this zone only
   * knows what to do with a URL.
   */
  @action
  canDropLink({ source }) {
    if (source.type === "sidebar-link") {
      return true;
    }
    return !webLinkPayload(source).containsFiles();
  }

  @action
  linkDropEffect({ source }) {
    return linkDropEffectFor(source);
  }

  @action
  createSectionFromLink({ source }) {
    if (source.type === "sidebar-link") {
      this.#splitOutLink(source.data);
      return;
    }

    const link = extractDroppedWebLink(webLinkPayload(source));
    if (!link) {
      return;
    }

    // No focused link: the link arrived filled in, and the title is the one
    // field the new section still needs, so the form's default focus lands
    // there.
    this.modal.show(SidebarSectionForm, {
      model: { link },
    });
  }

  /**
   * Splits a dragged row out into a section of its own: the create form opens
   * prefilled from the row, and only a saved creation removes the original
   * from the section it came from. Taking a row out of a public section is a
   * public change and asks first, like every other edit of one.
   */
  async #splitOutLink(dragData) {
    if (dragData.public && !(await this.#confirmPublicChange())) {
      return;
    }

    const result = await this.modal.show(SidebarSectionForm, {
      model: {
        link: {
          icon: dragData.icon || "link",
          name: dragData.name,
          value: dragData.value,
          segment: "primary",
        },
      },
    });

    if (result?.createdSection) {
      await this.#removeLinkFromOrigin(dragData);
    }
  }

  #confirmPublicChange() {
    return new Promise((resolve) => {
      this.dialog.yesNoConfirm({
        message: trustHTML(
          i18n("sidebar.sections.custom.update_public_confirm")
        ),
        didConfirm: () => resolve(true),
        didCancel: () => resolve(false),
      });
    });
  }

  async #removeLinkFromOrigin({ sectionId, linkId }) {
    const origin = this.currentUser.sidebar_sections.find(
      (section) => section.id === sectionId
    );
    if (!origin) {
      return;
    }

    try {
      // The whole links array rides along: the update endpoint reads order
      // from it, and an omitted link would jump to the front of the section.
      const response = await ajax(`/sidebar_sections/${sectionId}`, {
        type: "PUT",
        contentType: "application/json",
        dataType: "json",
        data: JSON.stringify({
          title: origin.title,
          links: origin.links.map((link) =>
            link.id === linkId ? { ...link, _destroy: "1" } : link
          ),
        }),
      });
      replaceUserSidebarSections(this.currentUser, [response.sidebar_section]);
    } catch (error) {
      popupAjaxError(error);
    }
  }
>>>>>>> refs/backport/source

  <template>
    <div class="sidebar-sections">
      <BlockOutlet @name="sidebar-blocks" />
      <CustomSections
        @collapsable={{@collapsableSections}}
        @toggleNavigationMenu={{@toggleNavigationMenu}}
      />

      <CategoriesSection
        @collapsable={{@collapsableSections}}
        @toggleNavigationMenu={{@toggleNavigationMenu}}
      />

      {{#if this.currentUser.display_sidebar_tags}}
        <TagsSection @collapsable={{@collapsableSections}} />
      {{/if}}

      {{#unless @hideApiSections}}
        <ApiSections @collapsable={{@collapsableSections}} />
      {{/unless}}
    </div>
  </template>
}
