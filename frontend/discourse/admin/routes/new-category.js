import { service } from "discourse/lib/service";
import { Promise } from "rsvp";
import { AUTO_GROUPS, SEARCH_PRIORITIES } from "discourse/lib/constants";
import { applyValueTransformer } from "discourse/lib/transformer";
import PermissionType from "discourse/models/permission-type";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";
import CategoryTypeChooserService from "discourse/services/category-type-chooser";

function getNewCategoryDefaultColors() {
  return applyValueTransformer("category-default-colors", {
    backgroundColor: "0088CC",
    textColor: "FFFFFF",
  });
}

export default class NewCategory extends DiscourseRoute {
  @service(() => CategoryTypeChooserService) categoryTypeChooser;
  @service router;

  deactivate() {
    this.categoryTypeChooser.reset();
  }

  beforeModel() {
    if (!this.currentUser?.can_create_category) {
      return this.router.replaceWith("/404");
    }
  }

  model() {
    return Promise.resolve(this.groupPermissions())
      .then((permissions) => {
        return this.newCategoryWithPermissions(permissions);
      })
      .catch(() => {
        return this.newCategoryWithPermissions(this.defaultGroupPermissions());
      });
  }

  newCategoryWithPermissions(group_permissions) {
    const { backgroundColor, textColor } = getNewCategoryDefaultColors();
    return this.store.createRecord("category", {
      color: backgroundColor,
      text_color: textColor,
      style_type: "icon",
      icon: "square-full",
      group_permissions,
      permission_groups: [
        this.site.groupsById[AUTO_GROUPS.everyone.id],
        ...this.site.groups.filter(
          (group) => group.id !== AUTO_GROUPS.everyone.id
        ),
      ],
      available_groups: this.site.groups.map((g) => g.name),
      allow_badges: true,
      topic_featured_link_allowed: true,
      custom_fields: {},
      category_setting: {},
      search_priority: SEARCH_PRIORITIES.normal,
      required_tag_groups: [],
      form_template_ids: [],
      minimum_required_tags: 0,
      subcategory_list_style: "rows_with_featured_topics",
      category_localizations: [],
    });
  }

  titleToken() {
    return i18n("category.create");
  }

  groupPermissions() {
    return this.defaultGroupPermissions();
  }

  defaultGroupPermissions() {
    return [
      {
        group_id: AUTO_GROUPS.everyone.id,
        group_name: this.site.groupsById[AUTO_GROUPS.everyone.id].name,
        permission_type: PermissionType.FULL,
      },
    ];
  }
}
