import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import dLoadingSpinner from "discourse/ui-kit/helpers/d-loading-spinner";
import { i18n } from "discourse-i18n";
import {
  bulkAddProposal,
  NEW_SECTION,
} from "../../lib/sidebar-organization.js";

export default class AddAllTopicsModal extends Component {
  @tracked error;
  @tracked destinations;
  @tracked destination;
  formData = {};
  #snapshot = this.args.model.editor.serializedSections;

  constructor() {
    super(...arguments);
    this.#load();
  }

  get showDestinationPicker() {
    return this.destinations.length > 1;
  }

  @action
  changeDestination(value, { name, set }) {
    set(name, value);
    this.destination = this.destinations.find(
      (option) => option.value === value
    );
  }

  @action
  apply() {
    const { editor } = this.args.model;
    if (editor.isDestroying || this.#snapshot !== editor.serializedSections) {
      this.error = i18n("documentation.organize.stale");
      return;
    }
    const { value, groups } = this.destination;
    if (value === NEW_SECTION) {
      editor.addTopicGroups(groups);
    } else {
      const { error } = editor.addUnindexedTopics({
        destination: value,
        topics: groups[0].topics,
      });
      if (error) {
        this.error = error;
        return;
      }
    }
    this.args.closeModal();
  }

  async #load() {
    const { editor } = this.args.model;
    const cancelled = () => this.isDestroying || editor.isDestroying;
    try {
      const destinations = await bulkAddProposal(editor, cancelled);
      if (!cancelled()) {
        this.destinations = destinations;
        this.destination = destinations[0];
        this.formData = { section_id: this.destination?.value };
      }
    } catch (error) {
      if (!cancelled()) {
        this.error =
          error instanceof Error ? error.message : extractError(error);
      }
    } finally {
      if (!this.isDestroying && editor.isDestroying) {
        this.error = i18n("documentation.organize.stale");
      }
    }
  }

  <template>
    <DModal
      @closeModal={{@closeModal}}
      @flash={{this.error}}
      @flashType="error"
      @title={{i18n "documentation.organize.add_all"}}
    >
      <:body>
        {{#if this.destination}}
          <p>{{i18n "documentation.organize.review"}}</p>
          {{#if this.showDestinationPicker}}
            <Form @data={{this.formData}} as |form|>
              <form.Field
                @format="full"
                @name="section_id"
                @onSet={{this.changeDestination}}
                @title={{i18n
                  "documentation.category_settings.sidebar_structure_editor.unindexed_topics.section_field"
                }}
                @type="select"
                as |field|
              >
                <field.Control @includeNone={{false}} as |select|>
                  {{#each this.destinations as |option|}}
                    <select.Option
                      @value={{option.value}}
                    >{{option.label}}</select.Option>
                  {{/each}}
                </field.Control>
              </form.Field>
            </Form>
          {{/if}}
          {{#each this.destination.groups as |group|}}
            {{#unless this.showDestinationPicker}}
              <h3>
                {{group.label}}
                {{#if (eq this.destination.value NEW_SECTION)}}
                  <small class="doc-category-organization__new-section">
                    {{i18n "documentation.organize.new_section"}}
                  </small>
                {{/if}}
              </h3>
            {{/unless}}
            <ul>
              {{#each group.topics as |topic|}}<li>{{topic.title}}</li>{{/each}}
            </ul>
          {{/each}}
        {{else if (eq this.destinations.length 0)}}
          <p>{{i18n "documentation.organize.no_missing_topics"}}</p>
        {{else if (not this.error)}}
          {{dLoadingSpinner}}
        {{/if}}
      </:body>
      <:footer>
        {{#if this.destination}}
          <DButton
            class="btn-primary"
            @action={{this.apply}}
            @disabled={{this.error}}
            @label="documentation.organize.apply"
          />
        {{/if}}
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
