import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import UserChooser from "discourse/select-kit/components/user-chooser";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

// The posts and topics settings form of `@embedding`.
export default class EmbeddingPostsAndTopics extends Component {
  @service siteSettings;
  @service toasts;

  get formData() {
    const embedding = this.args.embedding;

    return {
      embed_by_username: isEmpty(embedding.embed_by_username)
        ? null
        : [embedding.embed_by_username],
      embed_post_limit: embedding.embed_post_limit,
      embed_title_scrubber: embedding.embed_title_scrubber,
      embed_truncate: embedding.embed_truncate,
      embed_unlisted: embedding.embed_unlisted,
    };
  }

  @action
  async save(data) {
    try {
      await this.args.embedding.update({
        type: "posts_and_topics",
        ...data,
        embed_by_username: data.embed_by_username[0],
      });
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n("admin.embedding.posts_and_topics_settings_saved"),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DPageSubheader @titleLabel={{i18n "admin.embedding.posts_and_topics"}} />

    <Form @data={{this.formData}} @onSubmit={{this.save}} as |form|>
      <form.Field
        @name="embed_by_username"
        @title={{i18n "admin.embedding.embed_by_username"}}
        @type="custom"
        @validation="required"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectUser
              class="admin-embedding-posts-and-topics-form__embed_by_username"
              @describedBy={{field.describedBy}}
              @disabled={{field.disabled}}
              @id={{field.id}}
              @invalid={{if field.error true false}}
              @onChange={{legacyPickOne field.set}}
              @texts={{hash ariaLabel=field.title}}
              @value={{field.value}}
            />
          {{else}}
            <UserChooser
              class="admin-embedding-posts-and-topics-form__embed_by_username"
              @onChange={{field.set}}
              @options={{hash maximum=1 excludeCurrentUser=false}}
              @value={{field.value}}
            />
          {{/if}}
        </field.Control>
      </form.Field>
      <form.Field
        @format="large"
        @name="embed_post_limit"
        @title={{i18n "admin.embedding.embed_post_limit"}}
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @format="large"
        @name="embed_title_scrubber"
        @title={{i18n "admin.embedding.embed_title_scrubber"}}
        @type="input"
        as |field|
      >
        <field.Control placeholder="- site.com$" />
      </form.Field>
      <form.CheckboxGroup as |checkboxGroup|>
        <checkboxGroup.Field
          @name="embed_truncate"
          @title={{i18n "admin.embedding.embed_truncate"}}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </checkboxGroup.Field>

        <checkboxGroup.Field
          @name="embed_unlisted"
          @title={{i18n "admin.embedding.embed_unlisted"}}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </checkboxGroup.Field>
      </form.CheckboxGroup>
      <form.Submit @label="admin.embedding.save" />
    </Form>
  </template>
}
