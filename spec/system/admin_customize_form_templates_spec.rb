# frozen_string_literal: true

describe "Admin Customize Form Templates" do
  with_select_controls(false)

  let(:form_template_page) { PageObjects::Pages::FormTemplate.new }
  let(:structure_editor) do
    PageObjects::Components::CodeEditor.new(".form-templates__structure-editor")
  end
  let(:output_editor) { PageObjects::Components::CodeEditor.new(".form-templates__output-editor") }
  let(:toasts) { PageObjects::Components::Toasts.new }

  fab!(:admin)
  fab!(:form_template)
  fab!(:category)

  before do
    SiteSetting.enable_form_templates = true
    sign_in(admin)
  end

  describe "when visiting the page to customize form templates" do
    before { category.update!(form_template_ids: [form_template.id]) }

    # parity: form-templates.list
    # parity: form-templates.preview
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
      # parity: form-templates.edit.open
      it "opens the edit page from the edit button" do
        form_template_page.visit
        form_template_page.click_view_form_template
        form_template_page.find(".d-modal__footer .btn-primary").click
        expect(page).to have_current_path("/admin/customize/form-templates/#{form_template.id}")
      end

      # parity: form-templates.delete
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

    # parity: form-templates.output-template
    it "saves a new name and output template and stays on the edit page" do
      visit("/admin/customize/form-templates/#{form_template.id}")
      output = "## Report\n{{ answers.name }}"
      output_editor.set_input(output)
      form_template_page.type_in_template_name("Renamed template")
      form_template_page.click_save_button
      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(page).to have_current_path("/admin/customize/form-templates/#{form_template.id}")
      expect(form_template_page).to have_header_title("Renamed template")
      visit("/admin/customize/form-templates/#{form_template.id}")
      expect(output_editor).to have_value(output)
    end

    # parity: form-templates.edit
    it "prefills the form data" do
      visit("/admin/customize/form-templates/#{form_template.id}")
      expect(form_template_page).to have_name_value(form_template.name)
      expect(structure_editor).to have_value(form_template.template)
    end
  end

  describe "when visiting the page to create a new form template" do
    # parity: form-templates.new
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
      expect(page).to have_current_path(%r{/admin/customize/form-templates/\d+\z})
      expect(form_template_page).to have_name_value(sample_name)
    end

    # parity: form-templates.new.validations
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
      expect(page).to have_current_path(%r{/admin/customize/form-templates/\d+\z})
      expect(form_template_page).to have_name_value(sample_name)
    end

    # parity: form-templates.preview.all-types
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
            id: enter-id-here
            attributes:
              label: "Enter label here"
            validations:
              # enter validations here
        YAML
        "input" => <<~YAML.chomp,
          - type: input
            id: enter-id-here
            attributes:
              label: "Enter label here"
              placeholder: "Enter placeholder here"
            validations:
              # enter validations here
        YAML
        "textarea" => <<~YAML.chomp,
          - type: textarea
            id: enter-id-here
            attributes:
              label: "Enter label here"
              placeholder: "Enter placeholder here"
            validations:
              # enter validations here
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
            id: enter-id-here
            choices:
              - "Option 1"
              - "Option 2"
              - "Option 3"
            attributes:
              none_label: "Select an item"
              label: "Enter label here"
            validations:
              # enter validations here
        YAML
        "upload" => <<~YAML.chomp,
          - type: upload
            id: enter-id-here
            attributes:
              file_types: ".jpg, .png, .gif"
              allow_multiple: false
              label: "Enter label here"
            validations:
              # enter validations here
        YAML
        "multiselect" => <<~YAML.chomp,
          - type: multi-select
            id: enter-id-here
            choices:
              - "Option 1"
              - "Option 2"
              - "Option 3"
            attributes:
              none_label: "Select an item"
              label: "Enter label here"
            validations:
              # enter validations here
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

    fab!(:bug_report) { Fabricate(:form_template, name: "Bug report", template: <<~YAML) }
          - type: dropdown
            id: platform
            attributes:
              label: Platform
            choices: [PC]
        YAML

    before do
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_supported_locales = "en|fr"
    end

    # parity: form-templates.translate
    it "lets the admin translate, preview, save, and review texts whose original changed" do
      form_template_page.visit_edit(bug_report).click_translate_tab
      translations_page
        .select_language("fr")
        .fill_in_translation("Platform", "Plateforme")
        .fill_in_translation("PC", "Ordinateur")
        .preview
      expect(translations_page).to have_preview_label("Plateforme")

      translations_page.close_preview.save
      expect(translations_page).to have_language_option("2 of 3")

      bug_report.update!(template: bug_report.template.sub("label: Platform", "label: Device"))
      page.refresh

      expect(translations_page).to have_review_note("Platform")
      translations_page.keep_translation.save
      expect(translations_page).to have_no_review_note
      expect(translations_page).to have_translation("Device", "Plateforme")

      form_template_page.visit_edit(bug_report)
      structure_editor.set_input(bug_report.reload.template.sub("[PC]", "[Mac, Linux]"))
      form_template_page.click_save_button
      expect(dialog).to have_content(
        I18n.t(
          "admin_js.admin.form_templates.translation_removal_confirm",
          count: 1,
          languages: "French (Français)",
        ),
      )
      dialog.click_yes
      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(page).to have_current_path("/admin/customize/form-templates/#{bug_report.id}")
      form_template_page.click_translate_tab
      expect(page).to have_current_path(
        "/admin/customize/form-templates/#{bug_report.id}/translations",
      )
    end
  end
end
