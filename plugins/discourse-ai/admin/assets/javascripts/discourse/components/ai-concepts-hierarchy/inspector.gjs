import { concat, fn } from "@ember/helper";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import Lineage from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy/lineage";

const Inspector = <template>
  <aside class="ai-concepts-inspector" data-concept-id={{@node.id}}>
    <div class="ai-concepts-inspector__badges">
      <span
        class={{dConcatClass "ai-concepts-level" (if @node.isDeep "--deep")}}
      >
        {{i18n "discourse_ai.concepts.hierarchy.level" level=@node.level}}
      </span>
      <span class="ai-concept-status" data-status={{@node.status}}>
        {{i18n (concat "discourse_ai.concepts.statuses." @node.status)}}
      </span>
    </div>

    <h3 class="ai-concepts-inspector__name">{{@node.name}}</h3>

    {{#if @node.ancestors.length}}
      <Lineage @node={{@node}} @onSelect={{@onSelect}} />
    {{/if}}

    {{#if @node.isInversion}}
      <p class="ai-concepts-inspector__notice">
        {{dIcon "triangle-exclamation"}}
        {{i18n
          "discourse_ai.concepts.hierarchy.inversion_description"
          ratio=@node.inversionRatio
          parent=@node.parentNode.name
        }}
      </p>
    {{else if @node.isDeep}}
      <p class="ai-concepts-inspector__notice">
        {{dIcon "triangle-exclamation"}}
        {{i18n "discourse_ai.concepts.hierarchy.deep_description"}}
      </p>
    {{/if}}

    {{#if @details.description}}
      <p class="ai-concepts-inspector__description">
        {{@details.description}}
      </p>
    {{/if}}

    <dl class="ai-concepts-inspector__stats">
      <dt>{{i18n "discourse_ai.concepts.columns.topics"}}</dt>
      <dd>{{@node.topics_count}}</dd>
      <dt>
        {{i18n "discourse_ai.concepts.hierarchy.columns.subtree_topics"}}
      </dt>
      <dd>{{@node.totalTopics}}</dd>
      <dt>{{i18n "discourse_ai.concepts.hierarchy.columns.sub_concepts"}}</dt>
      <dd>{{@node.descendantCount}}</dd>
    </dl>

    {{#if @node.children.length}}
      <section class="ai-concepts-inspector__section">
        <h4 class="ai-concepts-inspector__heading">
          {{i18n "discourse_ai.concepts.hierarchy.inspector.children"}}
        </h4>
        <ul class="ai-concepts-inspector__list">
          {{#each @node.children key="id" as |child|}}
            <li class="ai-concepts-inspector__list-item">
              <DButton
                class="btn-link ai-concepts-inspector__list-link"
                @action={{fn @onSelect child}}
                @translatedLabel={{child.name}}
              />
              <span class="ai-concepts-inspector__list-value">
                {{child.totalTopics}}
              </span>
            </li>
          {{/each}}
        </ul>
      </section>
    {{/if}}

    {{#if @neighbors.length}}
      <section class="ai-concepts-inspector__section">
        <h4 class="ai-concepts-inspector__heading">
          {{i18n "discourse_ai.concepts.hierarchy.inspector.neighbors"}}
        </h4>
        <ul class="ai-concepts-inspector__list">
          {{#each @neighbors key="node.id" as |neighbor|}}
            <li class="ai-concepts-inspector__list-item">
              <DButton
                class="btn-link ai-concepts-inspector__list-link"
                @action={{fn @onSelect neighbor.node}}
                @translatedLabel={{neighbor.node.name}}
              />
              <span class="ai-concepts-inspector__list-value">
                {{neighbor.similarity}}
              </span>
            </li>
          {{/each}}
        </ul>
      </section>
    {{/if}}

    <div class="ai-concepts-inspector__actions">
      {{#if @node.children.length}}
        <DButton
          class="btn-default btn-small ai-concepts-inspector__zoom-btn"
          @action={{fn @onZoom @node}}
          @icon="magnifying-glass-plus"
          @label="discourse_ai.concepts.hierarchy.inspector.zoom"
        />
      {{/if}}
      {{#if @node.parentNode.parentNode}}
        <DButton
          class="btn-default btn-small ai-concepts-inspector__move-up-btn"
          @action={{fn @onMoveUp @node}}
          @disabled={{@isSaving}}
          @icon="arrow-up"
          @label="discourse_ai.concepts.hierarchy.move_up"
        />
      {{/if}}
      {{#if @node.parentNode}}
        <DButton
          class="btn-default btn-small ai-concepts-inspector__detach-btn"
          @action={{fn @onDetach @node}}
          @disabled={{@isSaving}}
          @icon="arrow-up-from-bracket"
          @label="discourse_ai.concepts.hierarchy.detach"
        />
      {{/if}}
      <DButton
        class="btn-default btn-small ai-concepts-inspector__merge-btn"
        @action={{fn @onMerge @node}}
        @icon="code-merge"
        @label="discourse_ai.concepts.merge.action"
      />
      <DButton
        class="btn-default btn-small ai-concepts-inspector__edit-btn"
        @icon="pencil"
        @label="discourse_ai.concepts.edit"
        @route="adminPlugins.show.discourse-ai-concepts.edit"
        @routeModels={{@node.id}}
      />
    </div>
  </aside>
</template>;

export default Inspector;
