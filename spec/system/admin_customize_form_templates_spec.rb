# frozen_string_literal: true

describe "Admin Customize Form Templates" do
  let(:form_template_page) { PageObjects::Pages::FormTemplate.new }
  let(:structure_editor) do
    PageObjects::Components::CodeEditor.new(".form-templates__structure-editor")
  end
  let(:output_editor) { PageObjects::Components::CodeEditor.new(".form-templates__output-editor") }

  def field_placeholder(key)
    I18n.t("admin_js.admin.form_templates.field_placeholders.#{key}")
  end

  fab!(:admin)
  fab!(:form_template)
  fab!(:category)

  before do
    SiteSetting.enable_form_templates = true
    sign_in(admin)
  end

  describe "when visiting the page to customize form templates" do
    before { category.update!(form_template_ids: [form_template.id]) }

    it "shows the template, the categories using it, and its structure and preview" do
      form_template_page.visit

      expect(form_template_page).to have_form_template_table
      expect(form_template_page).to have_form_template(form_template.name)
      expect(form_template_page).to have_category_in_template_row(category.name)

      form_template_page.click_view_form_template
      expect(form_template_page).to have_template_structure("- type: input")

      form_template_page.click_toggle_preview
      expect(form_template_page).to have_input_field("input")
    end

    context "when using the view template modal" do
      it "opens the edit page from the edit button" do
        form_template_page.visit
        form_template_page.click_view_form_template
        form_template_page.find(".d-modal__footer .btn-primary").click
        expect(page).to have_current_path("/admin/customize/form-templates/#{form_template.id}")
      end

      it "deletes the form template from the delete button" do
        form_template_page.visit
        original_template_name = form_template.name
        form_template_page.click_view_form_template
        form_template_page.find(".d-modal__footer .btn-danger").click
        form_template_page.find(".dialog-footer .btn-primary").click

        expect(form_template_page).to have_no_form_template(original_template_name)
      end
    end
  end

  describe "when visiting the page to edit a form template" do
    it "omits partial tags from output template autocomplete" do
      visit("/admin/customize/form-templates/#{form_template.id}")

      suggestions = output_editor.completions_for("{% ")
      expect(suggestions).to include("assign")
      expect(suggestions).not_to include("include", "render")
    end

    it "saves and reloads an output template" do
      visit("/admin/customize/form-templates/#{form_template.id}")
      output = "## Report\n{{ answers.name }}"
      output_editor.set_input(output)
      form_template_page.click_save_button
      expect(form_template_page).to have_form_template(form_template.name)
      visit("/admin/customize/form-templates/#{form_template.id}")
      expect(output_editor).to have_value(output)
    end

    it "prefills the form data" do
      visit("/admin/customize/form-templates/#{form_template.id}")
      expect(form_template_page).to have_name_value(form_template.name)
      expect(structure_editor).to have_value(form_template.template)
    end
  end

  describe "when visiting the page to create a new form template" do
    it "keeps Save and Preview disabled until the form is complete, then lets the admin preview and save" do
      form_template_page.visit_new

      expect(form_template_page).to have_save_button_with_state(disabled: true)
      expect(form_template_page).to have_preview_button_with_state(disabled: true)

      sample_name = "Preview Close Save Template"
      form_template_page.type_in_template_name(sample_name)
      expect(form_template_page).to have_save_button_with_state(disabled: true)
      expect(form_template_page).to have_preview_button_with_state(disabled: true)

      structure_editor.type_input("- type: input")
      expect(form_template_page).to have_save_button_with_state(disabled: false)
      expect(form_template_page).to have_preview_button_with_state(disabled: false)

      structure_editor.type_input("\n  id: name")

      form_template_page.click_preview_button
      expect(form_template_page).to have_preview_modal
      expect(form_template_page).to have_input_field("input")

      PageObjects::Modals::Base.new.close
      expect(form_template_page).to have_no_preview_modal

      form_template_page.click_save_button
      expect(page).to have_current_path("/admin/customize/form-templates")
      expect(form_template_page).to have_form_template_table
      expect(form_template_page).to have_form_template(sample_name)
    end

    it "shows the validation options and lets the admin save without previewing" do
      form_template_page.visit_new
      form_template_page.click_validations_button
      expect(form_template_page).to have_validations_modal
      PageObjects::Modals::Base.new.close
      expect(PageObjects::Modals::Base.new).to be_closed

      sample_name = "My First Template"
      form_template_page.type_in_template_name(sample_name)
      structure_editor.type_input("- type: input\n  id: name")
      form_template_page.click_save_button
      expect(page).to have_current_path("/admin/customize/form-templates")
      expect(form_template_page).to have_form_template_table
      expect(form_template_page).to have_form_template(sample_name)
    end

    it "renders every input type in the preview" do
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      tag3 = Fabricate(:tag)
      tag_group = Fabricate(:tag_group, tags: [tag1, tag2, tag3])
      form_template_page.visit_new
      form_template_page.type_in_template_name("New Template")
      template = <<~YAML
        - type: input
          id: i1
        - type: textarea
          id: t2
        - type: checkbox
          id: checkbox
        - type: dropdown
          id: dropdown
        - type: upload
          id: upload
        - type: multi-select
          id: multi-select
        - type: tag-chooser
          id: tag-chooser
          tag_group: "#{tag_group.name}"
      YAML

      structure_editor.type_input(template)
      form_template_page.click_preview_button

      YAML
        .safe_load(template)
        .each do |field|
          expect(form_template_page).to have_input_field_with_name(field["type"], field["id"])
        end

      tag_group.tags.each { |tag| expect(form_template_page).to have_tag_chooser_tag(tag) }
    end

    it "inserts checkbox, short-answer, and long-answer fields" do
      form_template_page.visit_new
      form_template_page.type_in_template_name("New Template")

      {
        "checkbox" => <<~YAML.chomp,
          - type: checkbox
            id: #{field_placeholder("id")}
            attributes:
              label: "#{field_placeholder("label")}"
            validations:
              # #{field_placeholder("validations")}
        YAML
        "input" => <<~YAML.chomp,
          - type: input
            id: #{field_placeholder("id")}
            attributes:
              label: "#{field_placeholder("label")}"
              placeholder: "#{field_placeholder("placeholder")}"
            validations:
              # #{field_placeholder("validations")}
        YAML
        "textarea" => <<~YAML.chomp,
          - type: textarea
            id: #{field_placeholder("id")}
            attributes:
              label: "#{field_placeholder("label")}"
              placeholder: "#{field_placeholder("placeholder")}"
            validations:
              # #{field_placeholder("validations")}
        YAML
      }.each do |field_type, snippet|
        structure_editor.set_input("")
        form_template_page.click_quick_insert(field_type)
        expect(structure_editor).to have_value_including(snippet)
      end
    end

    it "inserts dropdown, upload, and multiple-choice fields" do
      form_template_page.visit_new
      form_template_page.type_in_template_name("New Template")

      {
        "dropdown" => <<~YAML.chomp,
          - type: dropdown
            id: #{field_placeholder("id")}
            choices:
              - "#{field_placeholder("choices.first")}"
              - "#{field_placeholder("choices.second")}"
              - "#{field_placeholder("choices.third")}"
            attributes:
              none_label: "#{field_placeholder("none_label")}"
              label: "#{field_placeholder("label")}"
            validations:
              # #{field_placeholder("validations")}
        YAML
        "upload" => <<~YAML.chomp,
          - type: upload
            id: #{field_placeholder("id")}
            attributes:
              file_types: ".jpg, .png, .gif"
              allow_multiple: false
              label: "#{field_placeholder("label")}"
            validations:
              # #{field_placeholder("validations")}
        YAML
        "multiselect" => <<~YAML.chomp,
          - type: multi-select
            id: #{field_placeholder("id")}
            choices:
              - "#{field_placeholder("choices.first")}"
              - "#{field_placeholder("choices.second")}"
              - "#{field_placeholder("choices.third")}"
            attributes:
              none_label: "#{field_placeholder("none_label")}"
              label: "#{field_placeholder("label")}"
            validations:
              # #{field_placeholder("validations")}
        YAML
      }.each do |field_type, snippet|
        structure_editor.set_input("")
        form_template_page.click_quick_insert(field_type)
        expect(structure_editor).to have_value_including(snippet)
      end
    end
  end

  describe "when translating a form template" do
    let(:translations_page) { PageObjects::Pages::FormTemplateTranslations.new }
    let(:dialog) { PageObjects::Components::Dialog.new }

    fab!(:bug_report) do
      Fabricate(:form_template, name: "Bug report", locale: "en", template: <<~YAML)
          - type: dropdown
            id: platform
            attributes:
              label: Platform
            choices: [PC]
        YAML
    end

    before do
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_supported_locales = "en|fr"
    end

    it "lets the admin translate, preview, save, and review texts whose original changed" do
      form_template_page.visit_edit(bug_report).click_translate_tab
      translations_page
        .select_language("fr")
        .fill_in_translation("Platform", "Plateforme")
        .fill_in_translation("PC", "Ordinateur")
        .preview
      expect(translations_page).to have_preview_label("Plateforme")

      translations_page.close_preview.save
      language = LanguageNames.label("fr")
      expect(translations_page).to have_language_option(
        I18n.t(
          "admin_js.admin.form_templates.translations.locale_progress",
          language:,
          translated: 2,
          total: 3,
        ),
      )

      bug_report.update!(template: bug_report.template.sub("label: Platform", "label: Device"))
      page.refresh

      expect(translations_page).to have_review_note("Platform")
      translations_page.keep_translation.save
      expect(translations_page).to have_no_review_note
      expect(translations_page).to have_translation("Device", "Plateforme")

      form_template_page.visit_edit(bug_report)
      structure_editor.set_input(bug_report.reload.template.sub("[PC]", "[Mac]"))
      form_template_page.click_save_button
      expect(dialog).to have_content(
        I18n.t(
          "admin_js.admin.form_templates.translation_removal_confirm",
          count: 1,
          languages: language,
        ),
      )
      dialog.click_yes
      expect(page).to have_current_path("/admin/customize/form-templates")
    end
  end
end
