# frozen_string_literal: true

describe DiscourseAi::Admin::FormTemplateTranslationSuggestionsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:form_template) do
    Fabricate(:form_template, name: "Bug report", locale: "en", template: <<~YAML)
      - type: input
        id: steps
        attributes:
          label: Reproduction steps
    YAML
  end

  it "returns suggestions for missing translations without saving them" do
    enable_current_plugin
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "fr"
    model = assign_fake_provider_to(:ai_default_llm_model)
    agent = Fabricate(:ai_agent, default_llm_id: model.id)
    SiteSetting.ai_translation_short_text_translator_agent = agent.id
    SiteSetting.ai_translation_enabled = true
    sign_in(admin)

    service = FormTemplateTranslations.new(form_template)
    localization =
      service.save_manual!(
        locale: "fr",
        revision: service.revision,
        changes: [{ key: "name", text: "Signaler un bug" }],
      )
    label = service.editor_entries(localization).find { |entry| entry[:kind] == "label" }

    DiscourseAi::Completions::Llm.with_prepared_responses(
      [{ translations: ["Étapes pour reproduire"] }],
    ) do
      post "/admin/plugins/discourse-ai/form-template-translation-suggestions.json",
           params: {
             form_template_id: form_template.id,
             locale: "fr",
             revision: service.revision,
           }
    end

    expect(response.status).to eq(200)
    expect(response.parsed_body["suggestions"]).to eq(label[:key] => "Étapes pour reproduire")
    expect(localization.reload.entries.keys).to eq(["name"])

    DiscourseAi::Completions::Llm.with_prepared_responses(
      [{ translations: ["Rapport de bug", "Étapes pour reproduire"] }],
    ) do
      post "/admin/plugins/discourse-ai/form-template-translation-suggestions.json",
           params: {
             form_template_id: form_template.id,
             locale: "fr",
             revision: service.revision,
             keys: ["name", label[:key]],
           },
           as: :json
    end
    expect(response.status).to eq(200)
    expect(response.parsed_body["suggestions"]).to eq(
      "name" => "Rapport de bug",
      label[:key] => "Étapes pour reproduire",
    )
    expect(localization.reload.entries["name"]["text"]).to eq("Signaler un bug")

    DiscourseAi::Completions::Llm.with_prepared_responses(
      ["invalid response", { translations: ["Rapport"] }, "invalid response"],
    ) do
      post "/admin/plugins/discourse-ai/form-template-translation-suggestions.json",
           params: {
             form_template_id: form_template.id,
             locale: "fr",
             revision: service.revision,
             keys: ["name", label[:key]],
           },
           as: :json
    end
    expect(response.status).to eq(200)
    expect(response.parsed_body).to include(
      "suggestions" => {
        "name" => "Rapport",
      },
      "incomplete" => true,
    )
    expect(localization.reload.entries["name"]["text"]).to eq("Signaler un bug")

    DiscourseAi::Completions::Llm.with_prepared_responses(["invalid response"]) do
      post "/admin/plugins/discourse-ai/form-template-translation-suggestions.json",
           params: {
             form_template_id: form_template.id,
             locale: "fr",
             revision: service.revision,
           }
    end
    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"]).to include(
      I18n.t("discourse_ai.form_template_translation.invalid_response"),
    )
    expect(localization.reload.entries.keys).to eq(["name"])
  end

  it "reports AI suggestions only when the configured agent can translate" do
    enable_current_plugin
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "fr"
    model = assign_fake_provider_to(:ai_default_llm_model)
    agent = Fabricate(:ai_agent, default_llm_id: model.id)
    SiteSetting.ai_translation_short_text_translator_agent = agent.id
    SiteSetting.ai_translation_enabled = true
    sign_in(admin)

    path = "/admin/customize/form-templates/#{form_template.id}/translations.json"
    get path, params: { locale: "fr" }
    expect(response.parsed_body["ai_suggestions_available"]).to eq(true)
    agent.destroy!
    get path, params: { locale: "fr" }
    expect(response.parsed_body["ai_suggestions_available"]).to eq(false)
  end

  it "rejects a moderator's suggestion request" do
    enable_current_plugin
    sign_in(moderator)
    post "/admin/plugins/discourse-ai/form-template-translation-suggestions.json",
         params: {
           form_template_id: form_template.id,
           locale: "fr",
           revision: "invalid",
         }
    expect(response.status).to eq(404)
  end

  it "rejects suggestions when the source changes during translation" do
    enable_current_plugin
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "fr"
    model = assign_fake_provider_to(:ai_default_llm_model)
    SiteSetting.ai_translation_short_text_translator_agent =
      Fabricate(:ai_agent, default_llm_id: model.id).id
    SiteSetting.ai_translation_enabled = true
    sign_in(admin)
    revision = FormTemplateTranslations.new(form_template).revision
    DiscourseAi::Completions::Llm.with_prepared_responses(
      [{ translations: ["Rapport de bug", "Étapes"] }],
    ) do |provider|
      allow(provider).to receive(
        :perform_completion!,
      ).and_wrap_original do |original, *args, **kwargs|
        form_template.update!(name: "Updated bug report")
        original.call(*args, **kwargs)
      end
      post "/admin/plugins/discourse-ai/form-template-translation-suggestions.json",
           params: {
             form_template_id: form_template.id,
             locale: "fr",
             revision:,
           }
    end
    expect(response.status).to eq(409)
    expect(form_template.localizations).to be_empty
  end
end
