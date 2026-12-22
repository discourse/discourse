import Component from "@glimmer/component";
import { action } from "@ember/object";
import getURL from "discourse/lib/get-url";
import DAvatarFlair from "discourse/ui-kit/d-avatar-flair";
import { i18n } from "discourse-i18n";

export default class GroupFormFlair extends Component {
  demoAvatarUrl = getURL("/images/avatar.png");

  get hasFlair() {
    return this.args.transientData.flair_type !== "none";
  }

  get previewUrl() {
    const { flair_type, flair_icon, flair_url } = this.args.transientData;

    if (flair_type === "icon") {
      return flair_icon;
    }

    if (flair_type === "image") {
      return flair_url;
    }
  }

  @action
  async setImage(upload, { set }) {
    await set("flair_url", upload ? getURL(upload.url) : null);
    await set("flair_upload_id", upload?.id ?? null);
  }

  @action
  setType(type) {
    return this.args.form.set("flair_type", type);
  }

  <template>
    <div class="group-form-flair" ...attributes>
      <div class="group-form-flair__preview">
        <img alt class="group-form-flair__avatar" src={{this.demoAvatarUrl}} />

        {{#if this.hasFlair}}
          {{#if (or this.previewUrl @transientData.flair_bg_color)}}
            <DAvatarFlair
              @flairBgColor={{@transientData.flair_bg_color}}
              @flairColor={{@transientData.flair_color}}
              @flairName={{@transientData.name}}
              @flairUrl={{this.previewUrl}}
            />
          {{/if}}
        {{/if}}
      </div>

      <div class="group-form-flair__fields">
        <@form.ConditionalContent
          @activeName={{@transientData.flair_type}}
          @onChange={{this.setType}}
          as |conditional|
        >
          <conditional.Conditions as |Condition|>
            <Condition @name="none">
              {{i18n "groups.form.flair.none"}}
            </Condition>
            <Condition @name="icon">
              {{i18n "groups.form.flair.icon"}}
            </Condition>
            <Condition @name="image">
              {{i18n "groups.form.flair.image"}}
            </Condition>
          </conditional.Conditions>

          <conditional.Contents as |Content|>
            <Content @name="icon">
              <@form.Field
                @name="flair_icon"
                @showOptional={{false}}
                @showTitle={{false}}
                @title={{i18n "groups.form.flair.icon"}}
                @type="icon"
                as |field|
              >
                <field.Control @onlyAvailable={{false}} />
              </@form.Field>
            </Content>

            <Content @name="image">
              <@form.Field
                @helpText={{i18n "groups.flair_upload_description"}}
                @name="flair_url"
                @onSet={{this.setImage}}
                @showOptional={{false}}
                @showTitle={{false}}
                @title={{i18n "groups.form.flair.image"}}
                @type="image"
                as |field|
              >
                <field.Control @type="group_flair" />
              </@form.Field>
            </Content>
          </conditional.Contents>
        </@form.ConditionalContent>

        {{#if this.hasFlair}}
          <@form.Field
            @name="flair_bg_color"
            @showOptional={{false}}
            @title={{i18n "groups.form.flair.background_color"}}
            @type="color"
            as |field|
          >
            <field.Control />
          </@form.Field>

          {{#if (eq @transientData.flair_type "icon")}}
            <@form.Field
              @name="flair_color"
              @showOptional={{false}}
              @title={{i18n "groups.form.flair.icon_color"}}
              @type="color"
              as |field|
            >
              <field.Control />
            </@form.Field>
          {{/if}}
        {{/if}}
      </div>
    </div>
  </template>
}
