# frozen_string_literal: true

describe Jobs::FormTemplateLocalizationBackfill do
  fab!(:form_template) { Fabricate(:form_template, locale: "en") }
  fab!(:another_form_template, :form_template) { Fabricate(:form_template, locale: "en") }
  fab!(:manual_form_template, :form_template) { Fabricate(:form_template, locale: "en") }

  before do
    enable_current_plugin
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "fr"
    SiteSetting.ai_translation_backfill_hourly_rate = 1
    @model = assign_fake_provider_to(:ai_default_llm_model)
    SiteSetting.ai_translation_short_text_translator_agent =
      Fabricate(:ai_agent, default_llm_id: @model.id).id
    SiteSetting.ai_translation_enabled = true
  end

  it "resumes missing translations when credits return and rotates through pending forms" do
    manual_service = FormTemplateTranslations.new(manual_form_template)
    changes = manual_service.slots.keys.map { |key| { key:, text: "Texte" } }
    manual_service.save_manual!(locale: "fr", revision: manual_service.revision, changes:)

    allow(LlmCreditAllocation).to receive(:credits_available?).with(@model).and_return(false)
    expect_not_enqueued_with(job: :localize_form_template) { described_class.new.execute({}) }

    allow(LlmCreditAllocation).to receive(:credits_available?).with(@model).and_return(true)
    expect_enqueued_with(
      job: :localize_form_template,
      args: {
        form_template_id: form_template.id,
        locale: "fr",
      },
    ) { described_class.new.execute({}) }
    expect_enqueued_with(
      job: :localize_form_template,
      args: {
        form_template_id: another_form_template.id,
        locale: "fr",
      },
    ) { described_class.new.execute({}) }
  end

  it "does not enqueue a missing field when translations exhaust the available length" do
    manual_form_template.update!(template: <<~YAML)
      - type: input
        id: name
        attributes:
          label: Label
          placeholder: Placeholder
    YAML
    service = FormTemplateTranslations.new(manual_form_template)
    label = service.slots.find { |_, slot| slot[:kind] == "label" }.first
    service.save_manual!(
      locale: "fr",
      revision: service.revision,
      changes: [
        { key: "name", text: "a" * SiteSetting.max_form_template_title_length },
        { key: label, text: "a" * SiteSetting.max_form_template_content_length },
      ],
    )
    SiteSetting.ai_translation_backfill_hourly_rate = 100
    expect_not_enqueued_with(
      job: :localize_form_template,
      args: {
        form_template_id: manual_form_template.id,
        locale: "fr",
      },
    ) { described_class.new.execute({}) }
  end
end
