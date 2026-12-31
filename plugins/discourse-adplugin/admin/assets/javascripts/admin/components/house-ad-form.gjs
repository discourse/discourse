import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import Category from "discourse/models/category";
import CategorySelector from "discourse/select-kit/components/category-selector";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";
import { HOUSE_AD_ROUTES } from "../lib/house-ad-routes.js";
import HouseAdsRouteSelector from "./house-ads-route-selector.gjs";
import Preview from "./modal/preview.gjs";

export default class HouseAdForm extends Component {
  @service router;
  @service modal;
  @service dialog;
  @service toasts;
  @service siteSettings;
  @service site;

  get isNew() {
    return !this.args.model.id;
  }

  get routesEnabled() {
    return this.siteSettings.ad_plugin_routes_enabled;
  }

  get categoryDescription() {
    if (this.routesEnabled) {
      return i18n(
        "admin.adplugin.house_ads.category_chooser_description_with_routes"
      );
    }
    return i18n("admin.adplugin.house_ads.category_chooser_description");
  }

  get formData() {
    const model = this.args.model;
    return {
      id: model.id,
      name: model.name,
      html: model.html,
      visible_to_logged_in_users: model.visible_to_logged_in_users,
      visible_to_anons: model.visible_to_anons,
      category_ids: (model.categories || []).map((category) => category.id),
      group_ids: model.groups || [],
      routes: model.routes || [],
    };
  }

  /**
   * The held categories the site has loaded, for the legacy selector.
   *
   * TODO (select-kit-replacement-cleanup): Remove with the legacy selector.
   *
   * @param {number[]} ids - The held category ids.
   * @returns {Category[]} The categories found for them.
   */
  legacyCategories(ids) {
    return Category.findByIds(ids);
  }

  /**
   * Stores the legacy selector's categories as ids.
   *
   * TODO (select-kit-replacement-cleanup): Remove with the legacy selector.
   *
   * @param {Function} set - The field's setter.
   * @param {Category[]} categories - The picked categories.
   */
  @action
  setLegacyCategories(set, categories) {
    set(categories.map((category) => category.id));
  }

  previewDisabled(data) {
    return !data.html;
  }

  @action
  async save(data) {
    const isNew = !data.id;
    const payload = {
      name: data.name,
      html: data.html,
      visible_to_logged_in_users: data.visible_to_logged_in_users,
      visible_to_anons: data.visible_to_anons,
      category_ids: data.category_ids || [],
      group_ids: data.group_ids || [],
      routes: data.routes || [],
    };

    try {
      const result = await ajax(
        isNew
          ? `/admin/plugins/discourse-adplugin/house-ads`
          : `/admin/plugins/discourse-adplugin/house-ads/${data.id}`,
        {
          type: isNew ? "POST" : "PUT",
          data: payload,
        }
      );

      this.toasts.success({
        data: { message: i18n("saved") },
        duration: "short",
      });

      // The show route reads only the ids of the ad's categories.
      const categories = (data.category_ids || []).map((id) => ({ id }));
      const groups = data.group_ids ? [...data.group_ids] : [];
      const routes = data.routes ? [...data.routes] : [];

      const houseAds = this.args.houseAds;
      if (isNew) {
        const newAd = {
          id: result.house_ad.id,
          name: data.name,
          html: data.html,
          visible_to_logged_in_users: data.visible_to_logged_in_users,
          visible_to_anons: data.visible_to_anons,
          categories,
          groups,
          routes,
        };
        houseAds.push(newAd);
        this.router.transitionTo(
          "adminPlugins.show.houseAds.show",
          result.house_ad.id
        );
      } else {
        const updatedProps = {
          id: data.id,
          name: data.name,
          html: data.html,
          visible_to_logged_in_users: data.visible_to_logged_in_users,
          visible_to_anons: data.visible_to_anons,
          categories,
          groups,
          routes,
        };
        const existing = houseAds.find((ad) => ad.id === data.id);
        if (existing) {
          Object.assign(existing, updatedProps);
        }
        Object.assign(this.args.model, updatedProps);
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  delete() {
    if (this.isNew) {
      this.router.transitionTo("adminPlugins.show.houseAds.index");
      return;
    }

    return this.dialog.confirm({
      message: i18n("admin.adplugin.house_ads.confirm_delete"),

      didConfirm: async () => {
        try {
          await ajax(
            `/admin/plugins/discourse-adplugin/house-ads/${this.args.model.id}`,
            { type: "DELETE" }
          );
          removeValueFromArray(
            this.args.houseAds,
            this.args.houseAds.find((ad) => ad.id === this.args.model.id)
          );
          this.router.transitionTo("adminPlugins.show.houseAds.index");
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  openPreview(data) {
    this.modal.show(Preview, {
      model: { html: data.html },
    });
  }

  <template>
    <Form
      class="house-ad-form"
      @data={{this.formData}}
      @onSubmit={{this.save}}
      as |form data|
    >
      <form.Field
        @format="large"
        @name="name"
        @title={{i18n "admin.adplugin.house_ads.name"}}
        @type="input"
        @validation="required"
        as |field|
      >
        <field.Control />
      </form.Field>

      <form.Field
        @format="full"
        @name="html"
        @title={{i18n "admin.adplugin.house_ads.html"}}
        @type="code"
        @validation="required"
        as |field|
      >
        <field.Control @height={{270}} @lang="html" />
      </form.Field>

      <form.Field
        @name="visible_to_logged_in_users"
        @title={{i18n "admin.adplugin.house_ads.show_to_logged_in_users"}}
        @type="checkbox"
        as |field|
      >
        <field.Control />
      </form.Field>

      <form.Field
        @name="visible_to_anons"
        @title={{i18n "admin.adplugin.house_ads.show_to_anons"}}
        @type="checkbox"
        as |field|
      >
        <field.Control />
      </form.Field>

      <form.Field
        @description={{this.categoryDescription}}
        @format="large"
        @name="category_ids"
        @title={{i18n "admin.adplugin.house_ads.categories"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectCategory
              @describedBy={{field.describedBy}}
              @disabled={{field.disabled}}
              @id={{field.id}}
              @invalid={{if field.error true false}}
              @multiple={{true}}
              @onChange={{field.set}}
              @texts={{hash ariaLabel=field.title}}
              @value={{field.value}}
            />
          {{else}}
            <CategorySelector
              @categories={{this.legacyCategories field.value}}
              @onChange={{fn this.setLegacyCategories field.set}}
            />
          {{/if}}
        </field.Control>
      </form.Field>

      {{#if this.routesEnabled}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <form.Field
            @description={{i18n
              "admin.adplugin.house_ads.route_chooser_description"
            }}
            @format="large"
            @name="routes"
            @title={{i18n "admin.adplugin.house_ads.routes"}}
            @type="select"
            as |field|
          >
            <field.Control
              class="route-selector"
              @multiple={{true}}
              @options={{HOUSE_AD_ROUTES}}
              @variant="static"
            />
          </form.Field>
        {{else}}
          <form.Field
            @description={{i18n
              "admin.adplugin.house_ads.route_chooser_description"
            }}
            @format="large"
            @name="routes"
            @title={{i18n "admin.adplugin.house_ads.routes"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <HouseAdsRouteSelector
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        {{/if}}
      {{/if}}

      <form.Field
        @description={{i18n
          "admin.adplugin.house_ads.group_chooser_description"
        }}
        @format="large"
        @name="group_ids"
        @title={{i18n "admin.adplugin.house_ads.groups"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectGroup
              @describedBy={{field.describedBy}}
              @disabled={{field.disabled}}
              @id={{field.id}}
              @invalid={{if field.error true false}}
              @multiple={{true}}
              @onChange={{field.set}}
              @texts={{hash ariaLabel=field.title}}
              @value={{field.value}}
            />
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <GroupChooser
              @content={{this.site.groups}}
              @onChange={{field.set}}
              @value={{field.value}}
            />
          {{/if}}
        </field.Control>
      </form.Field>

      <form.Actions>
        <form.Submit @label="admin.adplugin.house_ads.save" />
        <form.Button
          @action={{fn this.openPreview data}}
          @disabled={{this.previewDisabled data}}
          @label="admin.adplugin.house_ads.preview"
        />
        {{#unless this.isNew}}
          <form.Button
            class="btn-danger"
            @action={{this.delete}}
            @label="admin.adplugin.house_ads.delete"
          />
        {{/unless}}
      </form.Actions>
    </Form>
  </template>
}
