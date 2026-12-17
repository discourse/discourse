import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import curryComponent from "ember-curry-component";
import FKFieldData from "discourse/form-kit/components/fk/field-data";
import FKLabel from "discourse/form-kit/components/fk/label";
import FKMeta from "discourse/form-kit/components/fk/meta";
import FKOptional from "discourse/form-kit/components/fk/optional";
import FKRow from "discourse/form-kit/components/fk/row";
import FKText from "discourse/form-kit/components/fk/text";
import FKTooltip from "discourse/form-kit/components/fk/tooltip";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

const RowColWrapper = <template>
  <FKRow as |row|>
    <row.Col @size={{@size}}>
      {{yield}}
    </row.Col>
  </FKRow>
</template>;

const EmptyWrapper = <template>
  {{! eslint-disable ember/template-no-yield-only }}
  {{yield}}
</template>;

export default class FKField extends Component {
  get wrapper() {
    if (this.args.size) {
      return RowColWrapper;
    } else {
      return EmptyWrapper;
    }
  }

  <template>
    {{#let (curryComponent FKFieldData this.args) as |FieldData|}}
      <FieldData as |field|>
        <this.wrapper @size={{@size}}>
          {{#if (has-block-params)}}
            <div
              class={{dConcatClass
                "form-kit__container"
                "form-kit__field"
                (if field.type (concat "form-kit__field-" field.type))
                (if field.error "has-error")
                (if field.disabled "is-disabled")
                (if field.format (concat "--" field.format))
              }}
              data-control-type={{field.type}}
              data-disabled={{field.disabled}}
              data-name={{field.name}}
              id={{concat "control-" field.normalizedName}}
              ...attributes
              {{didInsert (fn @registerField field.name field)}}
              {{willDestroy (fn @unregisterField field.name)}}
            >
              {{#if
                (and
                  field.showTitle
                  (or field.isHorizontal (not (eq field.type "checkbox")))
                )
              }}
                <FKLabel
                  class={{dConcatClass
                    "form-kit__container-title"
                    (if field.labelFormat (concat "--" field.labelFormat))
                  }}
                  id={{field.labelId}}
                  @fieldId={{field.id}}
                >
                  <span>{{field.title}}</span>

                  {{#if field.showOptional}}
                    <FKOptional @field={{field}} />
                  {{/if}}
                  <FKTooltip @field={{field}} />
                </FKLabel>
              {{/if}}

              {{#if (and field.description (not field.isHorizontal))}}
                <FKText
                  class={{dConcatClass
                    "form-kit__container-description"
                    (if field.labelFormat (concat "--" field.labelFormat))
                  }}
                  id={{field.descriptionId}}
                >{{field.description}}</FKText>
              {{/if}}

              <div class="form-kit__container-content">
                {{yield field}}

                {{#if field.helpText}}
                  <FKText
                    class="form-kit__container-help-text"
                    id={{field.helpTextId}}
                  >{{field.helpText}}</FKText>
                {{/if}}

                <FKMeta @error={{field.error}} @field={{field}} />
              </div>

              {{#if (and field.description field.isHorizontal)}}
                <FKText
                  class={{dConcatClass
                    "form-kit__container-description"
                    (if field.labelFormat (concat "--" field.labelFormat))
                  }}
                  id={{field.descriptionId}}
                >{{field.description}}</FKText>
              {{/if}}
            </div>
          {{else}}
            {{yield}}
          {{/if}}
        </this.wrapper>
      </FieldData>
    {{/let}}
  </template>
}
