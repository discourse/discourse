import CategoryTopicTemplateEditor from "discourse/components/category-topic-template-editor";
import { buildCategoryPanel } from "discourse/components/edit-category-panel";

export default class EditCategoryTopicTemplate extends buildCategoryPanel(
  "topic-template"
) {
  <template>
    <CategoryTopicTemplateEditor
      @category={{or this.transientData this.category}}
      @onChange={{this.form.set}}
    />
  </template>
}
