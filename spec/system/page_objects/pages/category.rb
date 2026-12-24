# frozen_string_literal: true

module PageObjects
  module Pages
    class Category < PageObjects::Pages::Base
      TOPIC_TITLE_PLACEHOLDER_ID = "category-topic-title-placeholder"

      def visit(category)
        page.visit("/c/#{category.id}")
        self
      end

      def visit_settings(category)
        page.visit("/c/#{category.slug}/edit/settings")
        self
      end

      def visit_moderation(category)
        page.visit("/c/#{category.slug}/edit/moderation")
        self
      end

      def visit_general(category, subcategory = nil)
        if subcategory
          page.visit("/c/#{category.slug}/#{subcategory.slug}/edit/general")
        else
          page.visit("/c/#{category.slug}/edit/general")
        end
        self
      end

      def visit_edit_template(category)
        page.visit("/c/#{category.slug}/edit/topic-template")
        self
      end

      def fill_topic_title_placeholder(value)
        fill_in TOPIC_TITLE_PLACEHOLDER_ID, with: value
      end

      def has_topic_title_placeholder?(value)
        has_field?(TOPIC_TITLE_PLACEHOLDER_ID, with: value)
      end

      def visit_edit_localizations(category)
        page.visit("/c/#{category.slug}/edit/localizations")
      end

      def visit_categories
        page.visit("/categories")
        self
      end

      def visit_new_category
        page.visit("/new-category/setup")
        self
      end

      def visit_security(category)
        page.visit("/c/#{category.slug}/edit/security")
        self
      end

      def visit_tags(category)
        page.visit("/c/#{category.slug}/edit/tags")
        self
      end

      def visit_appearance(category)
        visit_images(category)
        self
      end

      def visit_images(category)
        page.visit("/c/#{category.slug}/edit/images")
        self
      end

      def back_to_category
        find(".edit-category-page .back-button").click
        self
      end

      def set_style_color(color)
        find(".category-style-trigger").click
        find(".category-style-content input[name='color']").fill_in(with: color)
        find(".category-style-trigger").click
      end

      def has_style_icon?(name, color: nil)
        selector = ".category-style-trigger .d-icon-#{name}"
        return has_css?(selector) unless color

        has_css?(selector, style: { "color" => color })
      end

      def save_settings
        if page.has_css?(".d-floating-control-bar", wait: 0)
          find(".d-floating-control-bar .btn-primary").click
        else
          find("#save-category").click
        end
        self
      end

      def toggle_setting(setting, text = "")
        find(".edit-category-tab .#{setting} label.checkbox-label", text: text, visible: :all).click
        self
      end

      def has_form_template_enabled?
        find(".d-toggle-switch .toggle-template-type", visible: false)["aria-checked"] == "true"
      end

      D_EDITOR_SELECTOR = ".d-editor"

      def has_d_editor?
        page.has_selector?(D_EDITOR_SELECTOR)
      end

      def has_no_d_editor?
        page.has_no_selector?(D_EDITOR_SELECTOR)
      end

      def has_selected_template?(template_name)
        if SiteSetting.enable_new_select_controls
          return form_template_select.has_name?(*template_name.split(","))
        end

        has_css?(".select-category-template .select-kit-header[data-name='#{template_name}']")
      end

      def toggle_form_templates
        PageObjects::Components::DToggleSwitch.new(".toggle-template-type").toggle
        self
      end

      def toggle_advanced_settings
        PageObjects::Components::DToggleSwitch.new(".d-toggle-switch__checkbox").toggle
        self
      end

      def toggle_checkbox(label_text)
        find("label.checkbox-label", text: label_text).click
        self
      end

      def toggle_form_container(title)
        find(".form-kit__container", text: title).find("label.d-toggle-switch__label").click
        self
      end

      def select_form_template(template_name)
        if SiteSetting.enable_new_select_controls
          return form_template_select.select_by_name(template_name)
        end

        find(".select-category-template").click
        find(".select-kit-collection .select-kit-row", text: template_name).click
        find(".select-category-template").click
      end

      def form_template_select
        PageObjects::Components::UiKit::DSelect.by_identifier("category-form-templates")
      end

      def new_topic_button
        find("#create-topic")
      end

      def create_first_topic
        find(".empty-state__cta button").click
        self
      end

      def category_box(category)
        find(".category-boxes .category-box[data-category-id='#{category.id}']")
      end

      CATEGORY_NAVIGATION_NEW_NAV_ITEM_SELECTOR = ".category-navigation .nav-item_new"

      def has_no_new_topics?
        page.has_no_css?(CATEGORY_NAVIGATION_NEW_NAV_ITEM_SELECTOR)
      end

      def has_new_topics?
        page.has_css?(CATEGORY_NAVIGATION_NEW_NAV_ITEM_SELECTOR)
      end

      def click_new
        page.find(CATEGORY_NAVIGATION_NEW_NAV_ITEM_SELECTOR).click
      end

      def click_edit_category
        find(".navigation-controls .edit-category").click
        self
      end

      def has_public_access_message?
        page.has_content?(
          I18n.t(
            "js.category.permissions.everyone_full_access",
            everyone_group: ::Group[:everyone].name,
          ),
        )
      end

      def has_no_public_access_message?
        page.has_no_content?(
          I18n.t(
            "js.category.permissions.everyone_full_access",
            everyone_group: ::Group[:everyone].name,
          ),
        )
      end

      def has_setting_tab?(tab_name)
        tab_css = ".edit-category-#{tab_name}"
        page.has_css?(tab_css)
      end

      def has_no_setting_tab?(tab_name)
        tab_css = ".edit-category-#{tab_name}"
        page.has_no_css?(tab_css)
      end

      def has_changes_banner?
        page.has_css?(".d-floating-control-bar")
      end

      def has_powered_by_discourse?
        page.has_css?(".powered-by-discourse")
      end

      def changes_banner_is_clear_of_powered_by_discourse?
        page.evaluate_script(<<~JS)
          document.querySelector(".d-floating-control-bar").getBoundingClientRect().bottom <=
            document.querySelector(".powered-by-discourse").getBoundingClientRect().top
        JS
      end

      def has_category_title?(title)
        page.has_css?(".category-header h1", text: title)
      end

      def topic_posting_review_mode_chooser(simplified: true)
        if simplified
          PageObjects::Components::SelectKit.new(
            ".form-kit__field[data-name='category_setting.topic_posting_review_mode'] .combo-box",
          )
        else
          PageObjects::Components::SelectKit.new(".topic-posting-review-mode .combo-box")
        end
      end

      def topic_posting_review_group_chooser(simplified: true)
        if simplified
          PageObjects::Components::SelectKit.new(".form-kit .group-chooser")
        else
          PageObjects::Components::SelectKit.new(".topic-posting-review-mode .group-chooser")
        end
      end

      def has_posting_review_groups_error?
        page.has_content?(I18n.t("js.category.validations.groups_required"))
      end

      def has_no_posting_review_groups_error?
        page.has_no_content?(I18n.t("js.category.validations.groups_required"))
      end

      def has_topic_posting_review_mode?(mode, simplified: true)
        topic_posting_review_mode_chooser(simplified: simplified).has_selected_value?(mode)
      end

      def has_topic_posting_review_groups?(group, simplified: true)
        topic_posting_review_group_chooser(simplified: simplified).has_selected_value?(group.id)
      end
    end
  end
end
