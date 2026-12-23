import CategoryTopicTemplateEditor from "discourse/components/category-topic-template-editor";

const EditCategoryTopicTemplate = <template>
  <CategoryTopicTemplateEditor
    @category={{or @transientData @category}}
    @onChange={{@form.set}}
  />
</template>;

export default EditCategoryTopicTemplate;
