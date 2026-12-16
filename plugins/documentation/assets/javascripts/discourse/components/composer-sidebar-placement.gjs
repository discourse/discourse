import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { action, get } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import ComboBox from "discourse/select-kit/components/combo-box";
import { selectKitOptions } from "discourse/select-kit/components/select-kit";
import SelectKitRow from "discourse/select-kit/components/select-kit/select-kit-row";
import { i18n } from "discourse-i18n";
import {
  canPlaceTopic,
  placementChoice,
  sectionOptions,
} from "../lib/composer-placement.js";

function indentStyle(section) {
  return trustHTML(`--section-depth: ${section.parents.length}`);
}

const SubsectionRow = <template>
  {{#each @item.headings as |parent|}}
    <li
      aria-hidden="true"
      class="doc-composer-placement__parent"
      style={{indentStyle parent}}
    >{{parent.sectionName}}</li>
  {{/each}}
  <SelectKitRow
    aria-label={{@item.label}}
    class="doc-composer-placement__subsection"
    style={{indentStyle @item}}
    @index={{@index}}
    @item={{@item}}
    @selectKit={{@selectKit}}
    @value={{@value}}
  />
</template>;

@selectKitOptions({ headerAriaLabel: null })
class SidebarSectionChooser extends ComboBox {
  modifyComponentForRow(collection, item) {
    if (item.parents?.length) {
      return SubsectionRow;
    }
  }

  search(filter) {
    return super.search(filter).map((item, index, matches) => {
      if (!item.parents?.length) {
        return item;
      }
      const previous = matches[index - 1];
      const headings = item.parents.filter(
        (parent, depth) =>
          parent !== previous && parent !== previous?.parents?.[depth]
      );
      return { ...item, headings };
    });
  }

  validateCreate(filter, content) {
    const title = filter.trim();
    if ([...title].length > 255) {
      this.addError(i18n("form_kit.errors.too_long", { count: 255 }));
      return false;
    }
    return (
      title.length > 0 &&
      !this.rootSections?.some(
        (section) => section.text?.toLowerCase() === title.toLowerCase()
      ) &&
      !content.some(
        (item) => this.getName(item).toLowerCase() === title.toLowerCase()
      )
    );
  }
}

export default class ComposerSidebarPlacement extends Component {
  @service currentUser;
  @service siteSettings;

  get model() {
    return this.args.outletArgs.model;
  }

  get visible() {
    return canPlaceTopic(this.model, this.currentUser, this.siteSettings);
  }

  get choice() {
    return (
      placementChoice(this.model) ??
      this.sections.find((section) => section.current)
    );
  }

  @cached
  get sections() {
    return sectionOptions(
      get(this.model.category, "doc_category_index"),
      this.model.editingFirstPost ? this.model.topic.id : null
    );
  }

  @cached
  get options() {
    const options = [...this.sections];
    if (this.choice?.id === "new") {
      options.push({ id: "new", label: this.choice.title });
    }
    return options;
  }

  get headerLabel() {
    const id = this.choice?.id;
    const selected = id && this.options.find((option) => option.id === id);
    return selected
      ? i18n("documentation.placement.selected_section", {
          section: selected.label,
        })
      : i18n("documentation.placement.optional");
  }

  @action
  selectSection(id, item) {
    const model = this.model;
    const updated = { categoryId: model.categoryId, id };
    if (model.editingFirstPost) {
      updated.topicId = model.topic.id;
      const draft = placementChoice(model);
      updated.fromSectionId = draft ? draft.fromSectionId : this.choice?.id;
    }
    if (item?.isNew) {
      updated.id = "new";
      updated.title = item.label.trim();
    } else if (id === this.choice?.id) {
      return;
    }
    const unchanged = (updated.id ?? null) === (updated.fromSectionId ?? null);
    model.set("docSidebarChoice", unchanged ? null : updated);
  }

  <template>
    {{#if this.visible}}
      <div class="doc-composer-placement">
        <SidebarSectionChooser
          class="doc-composer-placement__chooser"
          @content={{this.options}}
          @labelProperty="sectionName"
          @nameProperty="label"
          @onChange={{this.selectSection}}
          @options={{hash
            allowAny=(not this.model.category.doc_index_section_limit_reached)
            filterable=true
            fullWidthOnMobile=true
            headerAriaLabel=this.headerLabel
            icon="folder"
            none=(if
              this.choice.id
              "documentation.placement.no_section"
              "documentation.placement.optional"
            )
            triggerOnChangeOnTab=false
          }}
          @rootSections={{this.model.category.doc_category_index}}
          @value={{this.choice.id}}
        />
      </div>
    {{/if}}
  </template>
}
