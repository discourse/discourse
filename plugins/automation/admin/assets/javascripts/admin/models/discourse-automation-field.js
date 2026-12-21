import { tracked } from "@glimmer/tracking";
import { trackedObject } from "@ember/reactive/collections";

export default class DiscourseAutomationField {
  static create(template, target, json = {}) {
    const field = new DiscourseAutomationField();
    field.acceptsPlaceholders = template.accepts_placeholders;
    field.acceptedContexts = template.accepted_contexts;
    field.targetName = target.name;
    field.targetType = target.type;
    field.name = template.name;
    field.component = template.component;
    field.isDisabled = template.read_only;

    if (json?.metadata) {
      for (const [key, value] of Object.entries(json.metadata)) {
        if (key !== "value") {
          field.metadata[key] = value;
        }
      }
    }

    // backwards compatibility with forced scriptable fields
    if (field.isDisabled) {
      field.metadata.value =
        template.default_value || template.value || json?.metadata?.value;
    } else {
      field.metadata.value =
        template.value || json?.metadata?.value || template.default_value;
    }

    // null is not a valid value for metadata.value
    if (field.metadata.value === null) {
      field.metadata.value = undefined;
    }

    field.isRequired = template.is_required;
    field.extra = trackedObject(template.extra);
    return field;
  }

  @tracked acceptsPlaceholders = false;
  @tracked component;
  @tracked extra = trackedObject();
  @tracked isDisabled = false;
  @tracked isRequired = false;
  @tracked metadata = trackedObject();
  @tracked name;
  @tracked targetType;
  @tracked targetName;

  toJSON() {
    return {
      name: this.name,
      target: this.targetType,
      component: this.component,
      metadata: this.metadata,
    };
  }
}
