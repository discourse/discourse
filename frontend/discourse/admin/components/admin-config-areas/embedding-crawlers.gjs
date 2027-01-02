import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

// The embedding crawlers form, for the `@embedding` the tab loaded.
export default class EmbeddingCrawlers extends Component {
  @service toasts;

  get formData() {
    const embedding = this.args.embedding;

    return {
      allowed_embed_selectors: embedding.allowed_embed_selectors,
      blocked_embed_selectors: embedding.blocked_embed_selectors,
      allowed_embed_classnames: embedding.allowed_embed_classnames,
    };
  }

  @action
  async save(data) {
    try {
      await this.args.embedding.update({ type: "crawlers", ...data });
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.embedding.crawler_settings_saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <Form @data={{this.formData}} @onSubmit={{this.save}} as |form|>
      <AdminConfigAreaCard
        @description="admin.embedding.crawlers_description"
        @heading="admin.embedding.content_extraction"
      >
        <:content>
          <form.Field
            @description={{i18n
              "admin.embedding.allowed_embed_selectors_description"
            }}
            @format="large"
            @name="allowed_embed_selectors"
            @showOptional={{false}}
            @title={{i18n "admin.embedding.allowed_embed_selectors"}}
            @type="input"
            as |field|
          >
            <field.Control placeholder="article, #story, .post" />
          </form.Field>
          <form.Field
            @description={{i18n
              "admin.embedding.blocked_embed_selectors_description"
            }}
            @format="large"
            @name="blocked_embed_selectors"
            @showOptional={{false}}
            @title={{i18n "admin.embedding.blocked_embed_selectors"}}
            @type="input"
            as |field|
          >
            <field.Control placeholder=".ad-unit, header" />
          </form.Field>
          <form.Field
            @description={{i18n
              "admin.embedding.allowed_embed_classnames_description"
            }}
            @format="large"
            @name="allowed_embed_classnames"
            @showOptional={{false}}
            @title={{i18n "admin.embedding.allowed_embed_classnames"}}
            @type="input"
            as |field|
          >
            <field.Control placeholder="emoji, classname" />
          </form.Field>
        </:content>
      </AdminConfigAreaCard>
      <form.Submit @label="admin.embedding.save" />
    </Form>
  </template>
}
