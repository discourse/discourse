import Form from "discourse/components/form";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Today's embedding crawlers form. `@controller` is its route's controller.
const EmbeddingCrawlers = <template>
  <DPageSubheader
    @descriptionLabel={{i18n "admin.embedding.crawlers_description"}}
    @titleLabel={{i18n "admin.embedding.crawlers"}}
  />

  <Form @data={{@controller.formData}} @onSubmit={{@controller.save}} as |form|>
    <form.Field
      @format="large"
      @name="allowed_embed_selectors"
      @title={{i18n "admin.embedding.allowed_embed_selectors"}}
      @type="input"
      as |field|
    >
      <field.Control placeholder="article, #story, .post" />
    </form.Field>
    <form.Field
      @format="large"
      @name="blocked_embed_selectors"
      @title={{i18n "admin.embedding.blocked_embed_selectors"}}
      @type="input"
      as |field|
    >
      <field.Control placeholder=".ad-unit, header" />
    </form.Field>
    <form.Field
      @format="large"
      @name="allowed_embed_classnames"
      @title={{i18n "admin.embedding.allowed_embed_classnames"}}
      @type="input"
      as |field|
    >
      <field.Control placeholder="emoji, classname" />
    </form.Field>
    <form.Submit @label="admin.embedding.save" />
  </Form>
</template>;

export default EmbeddingCrawlers;
