import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DiscourseURL from "discourse/lib/url";
import Category from "discourse/models/category";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { i18n } from "discourse-i18n";

export default class CreatePrivateSubcategory extends Component {
  @service site;

  @tracked accessGroups = null;
  @tracked restrictedParent = false;
  @tracked error = null;
  @tracked loadFailed = false;

  constructor() {
    super(...arguments);
    this.#loadAccessGroups();
  }

  get loading() {
    return this.accessGroups === null;
  }

  get noEligibleGroups() {
    return (
      !this.loadFailed && this.restrictedParent && !this.accessGroups?.length
    );
  }

  get submitDisabled() {
    return this.loadFailed || this.noEligibleGroups;
  }

  get title() {
    return i18n("category.create_private_subcategory.title", {
      categoryName: this.args.model.category.name,
    });
  }

  @action
  async create(data) {
    this.error = null;

    try {
      const result = await ajax(
        `/categories/${this.args.model.category.id}/create_restricted_child.json`,
        {
          type: "POST",
          data: {
            name: data.name,
            description: data.description,
            access_group_id: data.accessGroupId,
          },
        }
      );

      this.args.closeModal();
      const created = this.site.updateCategory(result.category);
      DiscourseURL.routeTo(`/c/${Category.slugFor(created)}/${created.id}`);
    } catch (e) {
      this.error = extractError(
        e,
        i18n("category.create_private_subcategory.error")
      );
    }
  }

  async #loadAccessGroups() {
    try {
      const result = await Category.reloadById(this.args.model.category.id);
      this.restrictedParent = !!result.category.read_restricted;
      this.accessGroups = result.category.restricted_child_access_groups ?? [];
    } catch (e) {
      this.accessGroups = [];
      this.loadFailed = true;
      this.error = extractError(
        e,
        i18n("category.create_private_subcategory.error")
      );
    }
  }

  <template>
    <DModal
      class="create-private-subcategory-modal"
      @closeModal={{@closeModal}}
      @inline={{@inline}}
      @title={{this.title}}
    >
      <:body>
        <DConditionalLoadingSpinner @condition={{this.loading}}>
          <Form @onSubmit={{this.create}} as |form|>
            {{#if this.error}}
              <form.Alert
                class="create-private-subcategory-modal__error"
                @type="error"
              >
                {{this.error}}
              </form.Alert>
            {{/if}}

            <form.Field
              @format="full"
              @name="name"
              @title={{i18n "category.name"}}
              @type="input"
              @validation="required"
              as |field|
            >
              <field.Control />
            </form.Field>

            <form.Field
              @format="full"
              @name="description"
              @title={{i18n "category.description"}}
              @type="textarea"
              as |field|
            >
              <field.Control />
            </form.Field>

            {{#if this.noEligibleGroups}}
              <form.Alert
                class="create-private-subcategory-modal__no-groups"
                @type="warning"
              >
                {{i18n
                  "category.create_private_subcategory.no_eligible_groups"
                }}
              </form.Alert>
            {{else if this.accessGroups.length}}
              <form.Field
                @description={{i18n
                  "category.create_private_subcategory.group_description"
                }}
                @format="full"
                @name="accessGroupId"
                @title={{i18n "category.create_private_subcategory.group"}}
                @type="select"
                @validation="required"
                as |field|
              >
                <field.Control as |select|>
                  <select.Option @value={{null}}>
                    {{i18n "category.create_private_subcategory.select_group"}}
                  </select.Option>
                  {{#each this.accessGroups as |group|}}
                    <select.Option @value={{group.id}}>
                      {{group.name}}
                    </select.Option>
                  {{/each}}
                </field.Control>
              </form.Field>
            {{/if}}

            <form.Actions>
              <form.Submit
                @disabled={{this.submitDisabled}}
                @label="category.create_private_subcategory.submit"
              />
              <DModalCancel @close={{@closeModal}} />
            </form.Actions>
          </Form>
        </DConditionalLoadingSpinner>
      </:body>
    </DModal>
  </template>
}
