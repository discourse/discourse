# frozen_string_literal: true

describe "Composer Form Template Validations" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:form_template) do
    Fabricate(
      :form_template,
      name: "Bug Reports",
      template:
        %Q(
        - type: input
          id: full-name
          attributes:
            label: "What is your full name?"
            placeholder: "John Doe"
          validations:
            required: true
            type: email
            minimum: 10

        - type: textarea
          id: full-text
          attributes:
            label: "Text"
            placeholder: "Full text"
          validations:
            required: false),
    )
  end

  fab!(:form_template_2) do
    Fabricate(
      :form_template,
      name: "Websites",
      template:
        "- type: input
  id: website-name
  attributes:
    label: What is your website name?
    placeholder: https://www.example.com
  validations:
    pattern: https?://.+",
    )
  end
  fab!(:category_with_template) do
    Fabricate(
      :category,
      name: "Reports",
      slug: "reports",
      topic_count: 2,
      form_template_ids: [form_template.id],
    )
  end
  fab!(:category_with_template_2) do
    Fabricate(
      :category,
      name: "Websites",
      slug: "websites",
      topic_count: 2,
      form_template_ids: [form_template_2.id],
    )
  end
  let(:category_page) { PageObjects::Pages::Category.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_title) { "A topic about Batman" }

  before do
    SiteSetting.enable_form_templates = true
    sign_in user
  end

  it "validates required, email type, min length, preview, inline layout, and stale error clearing" do
    category_page.visit(category_with_template)
    category_page.new_topic_button.click

    expect(composer).to have_form_template_field_required_indicator("input")

    composer.create
    expect(composer).to have_form_template_field_error(
      I18n.t("js.form_templates.errors.value_missing.default"),
    )
    expect(page).to have_css(
      ".title-input .popup-tip",
      text: I18n.t("js.composer.error.title_missing"),
    )

    field = composer.form_template_field("input")
    error = field.find(".form-template-field__error")
    expect(page.evaluate_script("getComputedStyle(arguments[0]).position", error)).to eq("static")
    expect(field).to have_css("p.form-template-field__error:last-child", count: 1)
    expect(
      page.evaluate_script("arguments[0].parentElement.matches('.form-template-field')", error),
    ).to eq(true)
    expect(field).to have_css("input[aria-invalid='true'][aria-describedby='#{error[:id]}']")

    composer.fill_title(topic_title)
    composer.create
    expect(field).to have_css(".form-template-field__error", count: 1, visible: :all)

    composer.fill_form_template_field("input", "Bruce Wayne")
    expect(composer).to have_form_template_field_error(
      I18n.t("js.form_templates.errors.type_mismatch.email"),
    )

    composer.fill_form_template_field("input", "b@b.com")
    expect(composer).to have_form_template_field_error(
      I18n.t("js.form_templates.errors.too_short", count: 10),
    )

    composer.fill_form_template_field("input", "bruce@example.com")
    expect(field).to have_no_css(".form-template-field__error", visible: :all)
    expect(field).to have_css("input[aria-invalid='false']:not([aria-describedby])")

    category_page.visit(category_with_template)
    category_page.new_topic_button.click
    composer.fill_title(topic_title)
    textarea = find("textarea")
    message = "This is a test message!"
    textarea.fill_in(with: message)

    expect(composer).to have_no_form_template_field_error(
      I18n.t("js.form_templates.errors.value_missing.default"),
    )
    expect(find(".d-editor-preview")).to have_content(message)

    composer.create
    expect(composer).to have_form_template_field_error(
      I18n.t("js.form_templates.errors.value_missing.default"),
    )

    category_page.visit(category_with_template)
    category_page.new_topic_button.click
    composer.create

    field = composer.form_template_field("input")
    expect(field).to have_css(
      ".form-template-field__error",
      text: I18n.t("js.form_templates.errors.value_missing.default"),
    )

    page.execute_script("arguments[0].value = 'bruce@example.com'", field.find("input"))
    expect(field).to have_css(".form-template-field__error")

    composer.create

    expect(field).to have_no_css(".form-template-field__error", visible: :all)
    expect(field).to have_css("input[aria-invalid='false']:not([aria-describedby])")
  end

  it "validates required checkboxes, required uploads, and pattern constraints" do
    form_template_with_checkbox =
      Fabricate(:form_template, name: "Checkbox Required", template: <<~YAML)
          - type: checkbox
            id: confirmation
            attributes:
              label: "Confirm"
            validations:
              required: true
        YAML
    checkbox_category = Fabricate(:category, form_template_ids: [form_template_with_checkbox.id])

    form_template_with_upload =
      Fabricate(
        :form_template,
        name: "Upload Required",
        template:
          %Q(
        - type: upload
          id: my-upload
          attributes:
            file_types: ".jpg, .png"
            label: "Upload a file"
          validations:
            required: true),
      )
    upload_category =
      Fabricate(
        :category,
        name: "Uploads",
        slug: "uploads",
        form_template_ids: [form_template_with_upload.id],
      )

    category_page.visit(checkbox_category)
    category_page.new_topic_button.click
    composer.fill_title(topic_title)
    composer.create

    expect(composer).to have_form_template_field_error(
      I18n.t("js.form_templates.errors.value_missing.checkbox"),
    )
    field = composer.form_template_field("checkbox")
    field.find("input").check
    expect(field).to have_no_css(".form-template-field__error", visible: :all)

    category_page.visit(upload_category)
    category_page.new_topic_button.click
    composer.fill_title(topic_title)
    composer.create

    expect(composer).to have_form_template_field_error(
      I18n.t("js.form_templates.errors.value_missing.default"),
    )

    category_page.visit(category_with_template_2)
    category_page.new_topic_button.click
    composer.fill_title(topic_title)
    composer.fill_form_template_field("input", "www.example.com")
    composer.create
    expect(composer).to have_form_template_field_error(
      I18n.t("js.form_templates.errors.pattern_mismatch"),
    )
  end
end
