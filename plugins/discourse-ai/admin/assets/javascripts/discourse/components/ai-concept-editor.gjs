import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import AiConceptChooser from "discourse/plugins/discourse-ai/discourse/components/ai-concept-chooser";
import AiConceptSelect from "discourse/plugins/discourse-ai/discourse/components/ai-concept-select";
import AiConceptMergeModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-concept-merge-modal";
import AiConceptPromoteTagModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-concept-promote-tag-modal";
import { reparentConcept } from "discourse/plugins/discourse-ai/discourse/lib/concept-hierarchy";

const CONCEPT_STATUSES = ["active", "candidate", "retired"];

function formatPercentage(value) {
  return `${Math.round((Number(value) || 0) * 100)}%`;
}

export default class AiConceptEditor extends Component {
  @service dialog;
  @service modal;
  @service router;
  @service siteSettings;
  @service toasts;

  #savedAncestors = tracked(null);
  #savedConcept = tracked(null);

  get concept() {
    return this.#savedConcept.value ?? this.args.model.concept;
  }

  get statusOptions() {
    return CONCEPT_STATUSES.map((status) => ({
      value: status,
      label: i18n(`discourse_ai.concepts.statuses.${status}`),
    }));
  }

  get initialParent() {
    if (this.concept.parent_id && this.concept.parent_name) {
      return {
        id: this.concept.parent_id,
        name: this.concept.parent_name,
      };
    }

    return null;
  }

  get canMerge() {
    return !this.args.model.isNew && this.concept.status !== "retired";
  }

  get canPromoteToTag() {
    return (
      !this.args.model.isNew &&
      this.concept.status !== "retired" &&
      this.siteSettings.tagging_enabled
    );
  }

  get cardHeading() {
    return this.args.model.isNew
      ? "discourse_ai.concepts.new"
      : "discourse_ai.concepts.edit_heading";
  }

  get ancestors() {
    return this.#savedAncestors.value ?? this.args.model.ancestors ?? [];
  }

  get level() {
    return this.ancestors.length + 1;
  }

  get isDeep() {
    return this.ancestors.length > this.args.model.maxDepth;
  }

  get grandparent() {
    return this.ancestors.at(-2);
  }

  get depthMapUrl() {
    return getURL(
      `/admin/plugins/discourse-ai/ai-concepts?view=depth_map&select=${this.concept.id}`
    );
  }

  get coOccurringConcepts() {
    return this.args.model.coOccurringConcepts || [];
  }

  get neighborConcepts() {
    return this.args.model.neighborConcepts || [];
  }

  get topicsTotal() {
    return (
      this.args.model.topicsTotal ??
      this.concept.topics_count ??
      (this.args.model.topics || []).length
    );
  }

  get taggedTopicsHeading() {
    return i18n("discourse_ai.concepts.tagged_topics_count", {
      count: this.topicsTotal,
    });
  }

  get topicsSummary() {
    const displayed = (this.args.model.topics || []).length;
    if (displayed > 0 && this.topicsTotal > displayed) {
      return i18n("discourse_ai.concepts.showing_top_topics", {
        shown: displayed,
        total: this.topicsTotal,
      });
    }

    return null;
  }

  get filterQuery() {
    if (this.concept.status === "retired" || this.topicsTotal <= 0) {
      return null;
    }

    const token =
      this.concept.slug?.trim() || this.#quoteFilterTerm(this.concept.name);
    return `concept:${token}`;
  }

  @cached
  get formData() {
    const concept = this.concept;

    return {
      name: concept.name || "",
      description: concept.description || "",
      aliases: (concept.aliases || []).join(", "),
      status: concept.status || "active",
      parent_id: concept.parent_id ?? null,
    };
  }

  @action
  async save(data) {
    const payload = {
      ai_concept: {
        name: data.name.trim(),
        description: (data.description || "").trim(),
        aliases: this.#parseAliases(data.aliases),
        status: data.status,
        parent_id: data.parent_id ? Number(data.parent_id) : null,
      },
    };

    try {
      if (this.args.model.isNew) {
        await ajax("/admin/plugins/discourse-ai/ai-concepts.json", {
          type: "POST",
          contentType: "application/json",
          data: JSON.stringify(payload),
        });
        this.toasts.success({
          data: { message: i18n("discourse_ai.concepts.saved") },
          duration: "short",
        });
        this.router.transitionTo(
          "adminPlugins.show.discourse-ai-concepts.index"
        );
      } else {
        const response = await ajax(
          `/admin/plugins/discourse-ai/ai-concepts/${this.concept.id}.json`,
          {
            type: "PUT",
            contentType: "application/json",
            data: JSON.stringify(payload),
          }
        );
        this.#applySaved(response);
        this.toasts.success({
          data: { message: i18n("discourse_ai.concepts.saved") },
          duration: "short",
        });
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  moveUp() {
    return this.#reparent(
      this.grandparent.id,
      i18n("discourse_ai.concepts.hierarchy.moved_up", {
        name: this.concept.name,
        parent: this.grandparent.name,
      })
    );
  }

  @action
  detach() {
    return this.#reparent(
      null,
      i18n("discourse_ai.concepts.hierarchy.detached", {
        name: this.concept.name,
      })
    );
  }

  @action
  openMergeModal() {
    this.modal.show(AiConceptMergeModal, {
      model: {
        concept: this.concept,
        onMerged: (canonical) => {
          this.router.transitionTo(
            "adminPlugins.show.discourse-ai-concepts.edit",
            canonical.id
          );
        },
      },
    });
  }

  @action
  openPromoteTagModal() {
    this.modal.show(AiConceptPromoteTagModal, {
      model: {
        concept: this.concept,
        topicsCount: this.topicsTotal,
      },
    });
  }

  @action
  deleteConcept() {
    return this.dialog.deleteConfirm({
      message: i18n("discourse_ai.concepts.confirm_delete", {
        name: this.concept.name,
      }),
      didConfirm: async () => {
        try {
          await ajax(
            `/admin/plugins/discourse-ai/ai-concepts/${this.concept.id}.json`,
            { type: "DELETE" }
          );
          this.toasts.success({
            data: { message: i18n("discourse_ai.concepts.deleted") },
            duration: "short",
          });
          this.router.transitionTo(
            "adminPlugins.show.discourse-ai-concepts.index"
          );
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  resetSavedConcept() {
    this.#savedAncestors.value = null;
    this.#savedConcept.value = null;
  }

  #applySaved(response) {
    this.#savedConcept.value = response.ai_concept;
    this.#savedAncestors.value = response.ancestors ?? null;
  }

  async #reparent(parentId, message) {
    try {
      this.#applySaved(await reparentConcept(this.concept.id, parentId));
      this.toasts.success({ data: { message }, duration: "short" });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #parseAliases(raw) {
    return String(raw || "")
      .split(",")
      .map((item) => item.trim())
      .filter(Boolean);
  }

  #quoteFilterTerm(value) {
    const trimmed = String(value || "").trim();
    if (!/[\s,+'"()]/.test(trimmed)) {
      return trimmed;
    }

    return trimmed.includes('"') ? `'${trimmed}'` : `"${trimmed}"`;
  }

  <template>
    <div
      class="ai-concept-editor admin-detail"
      ...attributes
      {{didUpdate this.resetSavedConcept @model.concept}}
    >
      <BackButton
        @label="discourse_ai.concepts.back"
        @route="adminPlugins.show.discourse-ai-concepts.index"
      />

      {{#if this.ancestors.length}}
        <AdminConfigAreaCard
          class="ai-concept-editor__hierarchy-card"
          @heading="discourse_ai.concepts.hierarchy.heading"
        >
          <:content>
            <nav
              aria-label={{i18n
                "discourse_ai.concepts.hierarchy.lineage_label"
              }}
              class="ai-concepts-lineage"
            >
              {{#each this.ancestors key="id" as |ancestor|}}
                <LinkTo
                  class="ai-concepts-lineage__ancestor"
                  @model={{ancestor.id}}
                  @route="adminPlugins.show.discourse-ai-concepts.edit"
                >
                  {{ancestor.name}}
                </LinkTo>
                {{dIcon "angle-right" class="ai-concepts-lineage__separator"}}
              {{/each}}
              <span class="ai-concepts-lineage__current">
                {{this.concept.name}}
              </span>
              <span
                class={{dConcatClass
                  "ai-concepts-level"
                  (if this.isDeep "--deep")
                }}
              >
                {{i18n
                  "discourse_ai.concepts.hierarchy.level"
                  level=this.level
                }}
              </span>
            </nav>

            {{#if this.isDeep}}
              <p class="ai-concept-editor__depth-notice">
                {{dIcon "triangle-exclamation"}}
                {{i18n "discourse_ai.concepts.hierarchy.deep_description"}}
              </p>
            {{/if}}

            <div class="ai-concept-editor__hierarchy-actions">
              {{#if this.grandparent}}
                <DButton
                  class="btn-default btn-small ai-concept-editor__move-up-btn"
                  @action={{this.moveUp}}
                  @icon="arrow-up"
                  @label="discourse_ai.concepts.hierarchy.move_up"
                />
              {{/if}}
              <DButton
                class="btn-default btn-small ai-concept-editor__detach-btn"
                @action={{this.detach}}
                @icon="arrow-up-from-bracket"
                @label="discourse_ai.concepts.hierarchy.detach"
              />
              <DButton
                class="btn-default btn-small ai-concept-editor__depth-map-link"
                @href={{this.depthMapUrl}}
                @icon="chart-bar"
                @label="discourse_ai.concepts.hierarchy.view_in_depth_map"
              />
            </div>
          </:content>
        </AdminConfigAreaCard>
      {{/if}}

      <AdminConfigAreaCard
        class="ai-concept-editor__card"
        @heading={{this.cardHeading}}
      >
        <:content>
          <Form
            class="ai-concept-editor__form"
            @data={{this.formData}}
            @onSubmit={{this.save}}
            as |form|
          >
            <form.Field
              @format="large"
              @name="name"
              @title={{i18n "discourse_ai.concepts.form.name"}}
              @type="input"
              @validation="required|length:1,80"
              as |field|
            >
              <field.Control />
            </form.Field>

            <form.Field
              @format="large"
              @helpText={{i18n "discourse_ai.concepts.form.description_help"}}
              @name="description"
              @title={{i18n "discourse_ai.concepts.form.description"}}
              @type="textarea"
              @validation="length:0,1000"
              as |field|
            >
              <field.Control />
            </form.Field>

            <form.Field
              @format="large"
              @helpText={{i18n "discourse_ai.concepts.form.aliases_help"}}
              @name="aliases"
              @title={{i18n "discourse_ai.concepts.form.aliases"}}
              @type="input"
              as |field|
            >
              <field.Control />
            </form.Field>

            <form.Field
              @format="medium"
              @name="status"
              @title={{i18n "discourse_ai.concepts.form.status"}}
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control
                @includeNone={{false}}
                @labelField="label"
                @options={{this.statusOptions}}
                @valueField="value"
                @variant="static"
              />
            </form.Field>

            <form.Field
              @format="large"
              @name="parent_id"
              @title={{i18n "discourse_ai.concepts.form.parent"}}
              @type="custom"
              as |field|
            >
              <field.Control>
                {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                {{#if this.siteSettings.enable_new_select_controls}}
                  <AiConceptSelect
                    @ariaLabelledBy={{field.labelId}}
                    @clearMode="button"
                    @describedBy={{field.describedBy}}
                    @excludeId={{this.concept.id}}
                    @id={{field.id}}
                    @invalid={{if field.error true false}}
                    @onChange={{field.set}}
                    @selectedConcept={{this.initialParent}}
                    @texts={{hash
                      placeholder=(i18n
                        "discourse_ai.concepts.form.parent_none"
                      )
                    }}
                    @value={{field.value}}
                  />
                {{else}}
                  <AiConceptChooser
                    class="ai-concept-editor__parent-chooser"
                    @excludeId={{this.concept.id}}
                    @onChange={{field.set}}
                    @options={{hash
                      clearable=true
                      none="discourse_ai.concepts.form.parent_none"
                    }}
                    @selectedConcept={{this.initialParent}}
                    @value={{field.value}}
                  />
                {{/if}}
              </field.Control>
            </form.Field>

            <form.Actions>
              <form.Submit />

              {{#if this.canPromoteToTag}}
                <form.Button
                  class="btn-default ai-concept-editor__promote-tag-btn"
                  @action={{this.openPromoteTagModal}}
                  @icon="tag"
                  @label="discourse_ai.concepts.promote_to_tag.action"
                />
              {{/if}}

              {{#if this.canMerge}}
                <form.Button
                  class="btn-default ai-concept-editor__merge-btn"
                  @action={{this.openMergeModal}}
                  @icon="code-merge"
                  @label="discourse_ai.concepts.merge.action"
                />
              {{/if}}

              {{#unless @model.isNew}}
                <form.Button
                  class="btn-danger ai-concept-editor__delete-btn"
                  @action={{this.deleteConcept}}
                  @icon="trash-can"
                  @label="discourse_ai.concepts.delete"
                />
              {{/unless}}
            </form.Actions>
          </Form>
        </:content>
      </AdminConfigAreaCard>

      {{#unless @model.isNew}}
        {{#if @model.children.length}}
          <AdminConfigAreaCard
            class="ai-concept-editor__children-card"
            @heading="discourse_ai.concepts.children"
          >
            <:content>
              <ul class="ai-concept-editor__children-list">
                {{#each @model.children as |child|}}
                  <li class="ai-concept-editor__child-item">
                    <LinkTo
                      @model={{child.id}}
                      @route="adminPlugins.show.discourse-ai-concepts.edit"
                    >
                      {{child.name}}
                    </LinkTo>
                    <span class="ai-concept-editor__child-topics">
                      {{i18n
                        "discourse_ai.concepts.hierarchy.topics_count"
                        count=child.topics_count
                      }}
                    </span>
                    <span
                      class="ai-concept-status"
                      data-status={{child.status}}
                    >
                      {{i18n
                        (if
                          (eq child.status "active")
                          "discourse_ai.concepts.statuses.active"
                          (if
                            (eq child.status "candidate")
                            "discourse_ai.concepts.statuses.candidate"
                            "discourse_ai.concepts.statuses.retired"
                          )
                        )
                      }}
                    </span>
                  </li>
                {{/each}}
              </ul>
            </:content>
          </AdminConfigAreaCard>
        {{/if}}

        <div class="ai-concept-editor__related-row">
          <AdminConfigAreaCard
            class="ai-concept-editor__neighbors-card"
            @description="discourse_ai.concepts.neighbor_concepts_description"
            @heading="discourse_ai.concepts.neighbor_concepts"
          >
            <:content>
              {{#if this.neighborConcepts.length}}
                <ul class="ai-concept-editor__related-list">
                  {{#each this.neighborConcepts as |neighbor|}}
                    <li class="ai-concept-editor__related-item">
                      <LinkTo
                        class="ai-concept-editor__related-link"
                        @model={{neighbor.id}}
                        @route="adminPlugins.show.discourse-ai-concepts.edit"
                      >
                        {{neighbor.name}}
                      </LinkTo>
                      <span class="ai-concept-editor__related-metric">
                        {{formatPercentage neighbor.similarity}}
                      </span>
                    </li>
                  {{/each}}
                </ul>
              {{else}}
                <p class="ai-concept-editor__empty-related">
                  {{i18n "discourse_ai.concepts.no_neighbor_concepts"}}
                </p>
              {{/if}}
            </:content>
          </AdminConfigAreaCard>

          <AdminConfigAreaCard
            class="ai-concept-editor__co-occurring-card"
            @description="discourse_ai.concepts.co_occurring_concepts_description"
            @heading="discourse_ai.concepts.co_occurring_concepts"
          >
            <:content>
              {{#if this.coOccurringConcepts.length}}
                <ul class="ai-concept-editor__related-list">
                  {{#each this.coOccurringConcepts as |related|}}
                    <li class="ai-concept-editor__related-item">
                      <LinkTo
                        class="ai-concept-editor__related-link"
                        @model={{related.id}}
                        @route="adminPlugins.show.discourse-ai-concepts.edit"
                      >
                        {{related.name}}
                      </LinkTo>
                      <span class="ai-concept-editor__related-metric">
                        {{i18n
                          "discourse_ai.concepts.shared_topics_count"
                          count=related.shared_topics_count
                        }}
                      </span>
                    </li>
                  {{/each}}
                </ul>
              {{else}}
                <p class="ai-concept-editor__empty-related">
                  {{i18n "discourse_ai.concepts.no_co_occurring_concepts"}}
                </p>
              {{/if}}
            </:content>
          </AdminConfigAreaCard>
        </div>

        <AdminConfigAreaCard
          class="ai-concept-editor__topics-card"
          @translatedDescription={{this.topicsSummary}}
          @translatedHeading={{this.taggedTopicsHeading}}
        >
          <:headerAction>
            {{#if this.filterQuery}}
              <LinkTo
                class="btn btn-default btn-small ai-concept-editor__filter-link"
                @query={{hash q=this.filterQuery}}
                @route="discovery.filter"
              >
                {{dIcon "filter"}}
                <span>{{i18n "discourse_ai.concepts.view_in_filter"}}</span>
              </LinkTo>
            {{/if}}
          </:headerAction>
          <:content>
            {{#if @model.topics.length}}
              <table class="d-table ai-concept-editor__topics-table">
                <thead class="d-table__header">
                  <tr>
                    <th>{{i18n
                        "discourse_ai.concepts.topic_columns.topic"
                      }}</th>
                    <th>
                      {{i18n "discourse_ai.concepts.topic_columns.primary"}}
                    </th>
                    <th>
                      {{i18n "discourse_ai.concepts.topic_columns.relevance"}}
                    </th>
                  </tr>
                </thead>
                <tbody class="d-table__body">
                  {{#each @model.topics as |topic|}}
                    <tr class="d-table__row">
                      <td class="d-table__cell --overview">
                        <a class="d-table__overview-link" href={{topic.url}}>
                          <span class="d-table__overview-name">
                            {{topic.title}}
                          </span>
                        </a>
                        {{#if topic.concepts.length}}
                          <div class="ai-concept-editor__topic-concepts">
                            {{#each topic.concepts as |topicConcept|}}
                              {{#if (eq topicConcept.id this.concept.id)}}
                                <span class="ai-concept-pill --current">
                                  {{topicConcept.name}}
                                </span>
                              {{else}}
                                <LinkTo
                                  class="ai-concept-pill"
                                  @model={{topicConcept.id}}
                                  @route="adminPlugins.show.discourse-ai-concepts.edit"
                                >
                                  {{topicConcept.name}}
                                </LinkTo>
                              {{/if}}
                            {{/each}}
                          </div>
                        {{/if}}
                      </td>
                      <td class="d-table__cell --detail">
                        <div class="d-table__mobile-label">
                          {{i18n "discourse_ai.concepts.topic_columns.primary"}}
                        </div>
                        {{#if topic.primary}}
                          {{i18n "discourse_ai.concepts.primary_badge"}}
                        {{else}}
                          {{i18n "discourse_ai.concepts.secondary_badge"}}
                        {{/if}}
                      </td>
                      <td class="d-table__cell --detail">
                        <div class="d-table__mobile-label">
                          {{i18n
                            "discourse_ai.concepts.topic_columns.relevance"
                          }}
                        </div>
                        {{formatPercentage topic.relevance}}
                      </td>
                    </tr>
                  {{/each}}
                </tbody>
              </table>
            {{else}}
              <p class="ai-concept-editor__empty-topics">
                {{i18n "discourse_ai.concepts.no_tagged_topics"}}
              </p>
            {{/if}}
          </:content>
        </AdminConfigAreaCard>
      {{/unless}}
    </div>
  </template>
}
