import Controller from "@ember/controller";
import { computed } from "@ember/object";

export default class GroupManageCategoriesController extends Controller {
  /**
   * TODO (select-kit-replacement-cleanup): Delete this controller with the legacy category
   * selectors, which read this as their blocked categories. The new controls need only `model`
   * and `siteSettings`, which the controller Ember generates in its place still has.
   *
   * @returns {import("discourse/models/category").default[]}
   */
  @computed(
    "model.watchingCategories.[]",
    "model.watchingFirstPostCategories.[]",
    "model.trackingCategories.[]",
    "model.regularCategories.[]",
    "model.mutedCategories.[]"
  )
  get selectedCategories() {
    return []
      .concat(
        this.model?.watchingCategories,
        this.model?.watchingFirstPostCategories,
        this.model?.trackingCategories,
        this.model?.regularCategories,
        this.model?.mutedCategories
      )
      .filter(Boolean);
  }
}
