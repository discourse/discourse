import Component from "@glimmer/component";
import { action } from "@ember/object";

export default class BaseField extends Component {
  static USER_BINDING_COMPONENTS = ["user", "users", "email_group_user"];

  get displayPlaceholders() {
    return (
      this.args.placeholders?.length && this.args.field?.acceptsPlaceholders
    );
  }

  @action
  mutValue(newValue, items) {
    const metadata = this.args.field.metadata;

    if (BaseField.USER_BINDING_COMPONENTS.includes(this.args.field.component)) {
      const previousValue = metadata.value;
      const previousIds = metadata.user_ids;
      const values = this.#valuesFor(newValue);
      const selectedItems = Array.isArray(items) ? items : [];
      const previousEntries = this.#previousEntries(previousValue, previousIds);

      const selectedIds = values.map((value, index) => {
        const selectedId = this.#accountId(selectedItems[index]);
        if (selectedId) {
          return selectedId;
        }

        const match = previousEntries.find(
          (entry) => !entry.used && entry.value === value
        );
        if (match) {
          match.used = true;
          return match.id;
        }

        return 0;
      });

      // Presence of selected_user_ids marks an explicit chooser selection
      // (including repairing an unresolved binding), separate from echoed
      // user_ids a stale form may resubmit.
      if (selectedIds.some((id) => id > 0)) {
        metadata.selected_user_ids = selectedIds;
      } else {
        metadata.selected_user_ids = undefined;
      }

      if (Array.isArray(newValue)) {
        metadata.user_ids = selectedIds;
      } else {
        metadata.user_ids = undefined;
      }

      metadata.unresolved = undefined;
    }

    metadata.value = newValue;
  }

  #valuesFor(newValue) {
    if (Array.isArray(newValue)) {
      return newValue;
    }

    if (newValue === undefined || newValue === null) {
      return [];
    }

    return [newValue];
  }

  #previousEntries(previousValue, previousIds) {
    if (!Array.isArray(previousValue) || !Array.isArray(previousIds)) {
      return [];
    }

    return previousValue.map((value, index) => ({
      value,
      id: Number(previousIds[index]) || 0,
      used: false,
    }));
  }

  #accountId(item) {
    let id;
    if (item?.isUser === true) {
      id = Number(item.userId ?? item.id);
    } else if (item?.type === "user") {
      // The new select controls hold the username as the id, and the account's id apart.
      id = Number(item.sourceId);
    } else {
      return 0;
    }

    return Number.isInteger(id) && id > 0 ? id : 0;
  }
}
