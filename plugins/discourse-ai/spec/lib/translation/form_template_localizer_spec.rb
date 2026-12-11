# frozen_string_literal: true

describe DiscourseAi::Translation::FormTemplateLocalizer do
  fab!(:form_template) do
    Fabricate(:form_template, name: "Bug report", locale: "en", template: <<~YAML)
        - type: input
          id: steps
          attributes:
            label: Reproduction steps
      YAML
  end

  before do
    enable_current_plugin
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "fr"
    model = assign_fake_provider_to(:ai_default_llm_model)
    agent = Fabricate(:ai_agent, default_llm_id: model.id)
    SiteSetting.ai_translation_short_text_translator_agent = agent.id
    SiteSetting.ai_translation_enabled = true
  end

  it "keeps manual edits made while automatic translation is running" do
    expect_enqueued_with(
      job: :localize_form_template,
      args: {
        form_template_id: form_template.id,
        locale: "fr",
      },
    ) { form_template.update!(name: "Updated bug report") }

    response = { translations: ["Rapport de bug", "Étapes pour reproduire"] }
    DiscourseAi::Completions::Llm.with_prepared_responses([response]) do |provider|
      allow(provider).to receive(
        :perform_completion!,
      ).and_wrap_original do |original, *args, **kwargs|
        service = FormTemplateTranslations.new(form_template)
        service.save_manual!(
          locale: "fr",
          revision: service.revision,
          changes: [{ key: "name", text: "Signaler un bug" }],
        )
        original.call(*args, **kwargs)
      end
      Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr")
    end

    expect(form_template.localizations.find_by!(locale: "fr").entries.values).to contain_exactly(
      a_hash_including("text" => "Signaler un bug", "origin" => "manual"),
      a_hash_including("text" => "Étapes pour reproduire", "origin" => "ai"),
    )
  end

  it "recovers translations by splitting a malformed batch" do
    DiscourseAi::Completions::Llm.with_prepared_responses(
      [
        "invalid response",
        { translations: ["Rapport de bug"] },
        { translations: ["Étapes pour reproduire"] },
      ],
    ) { Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr") }

    expect(form_template.localizations.find_by!(locale: "fr").entries.values).to contain_exactly(
      a_hash_including("text" => "Rapport de bug"),
      a_hash_including("text" => "Étapes pour reproduire"),
    )
  end

  it "keeps successful translations when an unrecoverable response causes a job retry" do
    DiscourseAi::Completions::Llm.with_prepared_responses(
      ["invalid response", { translations: ["Rapport de bug"] }, "invalid response"],
    ) do
      expect do
        Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr")
      end.to raise_error(StandardError, "Invalid form template translation response")
    end
    localization = form_template.localizations.find_by!(locale: "fr")
    expect(localization.entries.values).to contain_exactly(
      a_hash_including("text" => "Rapport de bug"),
    )

    DiscourseAi::Completions::Llm.with_prepared_responses(
      [{ translations: ["Étapes pour reproduire"] }],
    ) { Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr") }
    expect(localization.reload.entries.values).to contain_exactly(
      a_hash_including("text" => "Rapport de bug"),
      a_hash_including("text" => "Étapes pour reproduire"),
    )
  end

  it "uses space freed by a shorter translation for other fields in the batch" do
    form_template.update!(template: <<~YAML)
      - type: input
        id: steps
        attributes:
          label: Reproduction steps
          placeholder: Enter steps
    YAML
    service = FormTemplateTranslations.new(form_template)
    label = service.slots.find { |_, slot| slot[:kind] == "label" }.first
    placeholder = service.slots.find { |_, slot| slot[:kind] == "placeholder" }.first
    localization =
      service.save_manual!(
        locale: "fr",
        revision: service.revision,
        changes: [
          { key: placeholder, text: "a" * (SiteSetting.max_form_template_title_length - 1) },
        ],
      )
    localization.update!(
      entries:
        localization.entries.merge(
          label => {
            "text" => "a" * SiteSetting.max_form_template_content_length,
            "source" => service.source_fingerprint(service.slots[label]),
            "origin" => "ai",
          },
        ),
    )
    form_template.update!(template: form_template.template.sub("Reproduction steps", "Steps"))

    DiscourseAi::Completions::Llm.with_prepared_responses([{ translations: %w[Rapport Étapes] }]) do
      Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr")
    end
    expect(localization.reload.entries["name"]["text"]).to eq("Rapport")
    expect(localization.entries[label]["text"]).to eq("Étapes")
  end

  it "does not retry a rejected translation until its source changes" do
    model =
      DiscourseAi::Translation.llm_model_for_agent(
        SiteSetting.ai_translation_short_text_translator_agent,
      )
    DiscourseAi::Completions::Llm.with_prepared_responses(
      [{ translations: ["a" * (SiteSetting.max_form_template_title_length + 1), "Étapes"] }],
    ) { Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr") }

    localization = form_template.localizations.find_by!(locale: "fr")
    service = FormTemplateTranslations.new(form_template)
    expect(
      service.editor_entries(localization).find { |entry| entry[:key] == "name" }[:translation],
    ).to eq("")
    expect(described_class.pending?(service, localization, model:)).to eq(false)

    form_template.update!(name: "New bug report")
    DiscourseAi::Completions::Llm.with_prepared_responses([{ translations: ["Rapport"] }]) do
      Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr")
    end
    expect(localization.reload.entries["name"]["text"]).to eq("Rapport")
  end

  it "fails when the single-field fallback returns no translation" do
    translator = instance_double(DiscourseAi::Translation::ShortTextTranslator, translate: "")
    allow(DiscourseAi::Translation::ShortTextTranslator).to receive(:new).and_return(translator)
    error = DiscourseAi::Completions::ContextPreparation::Error.new("hard_overflow")
    DiscourseAi::Completions::Llm.with_prepared_responses([error]) do
      expect do
        Jobs::LocalizeFormTemplate.new.execute(form_template_id: form_template.id, locale: "fr")
      end.to raise_error(DiscourseAi::Translation::FormTemplateLocalizer::InvalidResponse)
    end
  end
end
