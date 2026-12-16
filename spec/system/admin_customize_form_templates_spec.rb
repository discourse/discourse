# frozen_string_literal: true

describe "Admin Customize Form Templates" do
  let(:form_template_page) { PageObjects::Pages::FormTemplate.new }
  let(:structure_editor) do
    PageObjects::Components::CodeEditor.new(".form-templates__structure-editor")
  end
  let(:output_editor) { PageObjects::Components::CodeEditor.new(".form-templates__output-editor") }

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

  describe "when editing translations" do
    fab!(:legacy_template) { Fabricate(:form_template, name: "Bug report", template: <<~YAML) }
          - type: input
            id: summary
            attributes:
              label: Summary
          - type: textarea
            id: details
            attributes:
              label: Details
        YAML

    before do
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_supported_locales = "en|fr"
    end

    it "lets the admin set a legacy form’s source language and add, edit, and remove translations" do
      form_template_page.visit_edit(legacy_template)
      expect(form_template_page).to have_unknown_source_locale
      expect(structure_editor).to have_value(legacy_template.template)

      form_template_page.select_source_locale("de")
      form_template_page.click_add_localization
      form_template_page.select_new_localization_locale("en")
      form_template_page.fill_in_localization(
        "en",
        {
          summary: {
            label: "Localized summary",
          },
          details: {
            label: "Localized details",
          },
        }.to_json,
      )
      form_template_page.click_add_localization
      form_template_page.select_new_localization_locale("fr")
      form_template_page.fill_in_localization("fr", { summary: { label: "Résumé" } }.to_json)
      form_template_page.click_save_button
      expect(page).to have_current_path("/admin/customize/form-templates")

      form_template_page.click_view_form_template(name: legacy_template.name)
      form_template_page.click_toggle_preview
      expect(form_template_page).to have_preview_label("Summary")
      expect(form_template_page).to have_no_preview_label("Localized summary")
      form_template_page.click_edit_from_view_modal

      expect(form_template_page).to have_source_locale("de")
      expect(form_template_page).to have_localization_text("en", "Localized summary")
      expect(form_template_page).to have_localization_text("fr", "Résumé")
      expect(structure_editor).to have_value(legacy_template.template)

      form_template_page.fill_in_localization("fr", "")
      form_template_page.click_save_button
      expect(form_template_page).to have_localization_error("fr")
      expect(page).to have_current_path("/admin/customize/form-templates/#{legacy_template.id}")

      form_template_page.fill_in_localization("fr", { summary: { label: "Synthèse" } }.to_json)
      form_template_page.type_in_localization("fr", " ")
      expect(form_template_page).to have_focused_localization_text("fr")
      structure_editor.set_input(<<~YAML)
        - type: input
          id: summary
          attributes:
            label: Summary
      YAML
      form_template_page.click_save_button
      expect(page).to have_current_path("/admin/customize/form-templates")

      form_template_page.visit_edit(legacy_template)
      expect(form_template_page).to have_localization_text("en", "Localized details")
      expect(form_template_page).to have_localization_text("fr", "Synthèse")
      form_template_page.click_remove_localization_for_locale("en")
      form_template_page.click_save_button
      expect(page).to have_current_path("/admin/customize/form-templates")

      form_template_page.visit_edit(legacy_template)
      expect(form_template_page).to have_localization_text("fr", "Synthèse")
      expect(form_template_page).to have_no_localization_row("en")
    end

    it "starts a new translation with only the text from the current YAML" do
      form_template_page.visit_edit(legacy_template)
      form_template_page.select_source_locale("en")
      structure_editor.set_input(<<~YAML)
        - type: dropdown
          id: 1
          attributes:
            label: Severity
            none_label: Select a severity
          choices: [High, Low, 0.0000001]
          validations:
            required: true
      YAML

      form_template_page.click_add_localization
      form_template_page.select_new_localization_locale("fr")

      expect(form_template_page).to have_localization_text(
        "fr",
        JSON.pretty_generate(
          "1": {
            label: "Severity",
            none_label: "Select a severity",
            choices: {
              High: "High",
              Low: "Low",
              "1e-7": "1e-7",
            },
          },
        ),
      )

      form_template_page.click_save_button
      expect(page).to have_current_path("/admin/customize/form-templates")
    end

    it "hides the translations section when content localization is disabled" do
      SiteSetting.content_localization_enabled = false

      form_template_page.visit_edit(legacy_template)

      expect(form_template_page).to have_no_localizations_section
    end
  end
end
