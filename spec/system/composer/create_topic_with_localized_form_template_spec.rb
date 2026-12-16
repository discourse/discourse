# frozen_string_literal: true

RSpec.describe "Creating a topic with a localized form template" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:form_template) { Fabricate(:form_template, locale: "en", template: <<~YAML) }
        - type: input
          id: summary
          attributes:
            label: Summary
            description: Describe the problem.
            placeholder: Enter a summary
          validations:
            required: true
        - type: dropdown
          id: impact
          attributes:
            label: Impact
            none_label: Select an impact
          choices:
            - High
            - Low
        - type: multi-select
          id: platforms
          attributes:
            label: Platforms
          choices:
            - Desktop
            - Mobile
      YAML
  fab!(:category) { Fabricate(:category, form_template_ids: [form_template.id]) }

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  before do
    SiteSetting.enable_form_templates = true
    SiteSetting.show_preview_for_form_templates = true
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "en|fr"
    SiteSetting.allowed_user_locales = "en|fr"
    user.update!(locale: "fr")

    form_template.localizations.create!(
      locale: "fr",
      translations: {
        fields: {
          summary: {
            label: {
              text: "Résumé",
              source: "Summary",
            },
            description: {
              text: "Décrivez le problème.",
              source: "Describe the problem.",
            },
            placeholder: {
              text: "Saisissez un résumé",
              source: "Enter a summary",
            },
          },
          impact: {
            none_label: {
              text: "Sélectionnez un impact",
              source: "Select an impact",
            },
            choices: {
              High: {
                text: "Priorité",
                source: "High",
              },
              Low: {
                text: "Priorité",
                source: "Low",
              },
            },
          },
          platforms: {
            choices: {
              Desktop: {
                text: "Ordinateur",
                source: "Desktop",
              },
            },
          },
        },
      },
    )
    sign_in(user)
  end

  it "lets the user read translated copy and preview and post the original headings and option values" do
    category_page.visit(category)
    category_page.create_first_topic

    expect(composer).to have_form_template_field_label("Résumé")
    expect(composer).to have_form_template_field_description("Décrivez le problème.")
    expect(composer).to have_form_template_field_required_indicator("input")
    expect(composer.form_template_control("summary")[:placeholder]).to eq("Saisissez un résumé")

    impact = composer.form_template_control("impact")
    expect(impact).to have_css("option", text: "Sélectionnez un impact", visible: :all)
    expect(impact).to have_css("option", exact_text: "Priorité", count: 2, visible: :all)
    impact.find("option[value='Low']", visible: :all).select_option
    composer.form_template_control("platforms").select("Ordinateur")
    composer.form_template_control("platforms").select("Mobile")
    composer.fill_title("A report about an unexpected result")
    composer.fill_form_template_field("input", "The result was missing from the report.")

    expected =
      /Summary\s+The result was missing from the report\.\s+Impact\s+Low\s+Platforms\s+Desktop\s+Mobile/
    expect(composer.preview).to have_text(expected)

    composer.create

    expect(topic_page).to have_post_content(post_number: 1, content: expected)
  end
end
