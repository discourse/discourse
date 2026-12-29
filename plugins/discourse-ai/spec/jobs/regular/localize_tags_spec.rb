# frozen_string_literal: true

describe Jobs::LocalizeTags do
  subject(:job) { described_class.new }

  def localize_all_tags(*locales)
    Tag.all.each do |tag|
      locales.each { |locale| Fabricate(:tag_localization, tag:, locale:, name: "x") }
    end
  end

  before do
    assign_fake_provider_to(:ai_default_llm_model)
    enable_current_plugin
    SiteSetting.ai_translation_enabled = true
    SiteSetting.content_localization_supported_locales = "pt_BR|zh_CN"

    Jobs.run_immediately!
  end

  it "does nothing when DiscourseAi::Translation is disabled" do
    SiteSetting.discourse_ai_enabled = false

    DiscourseAi::Translation::TagLocalizer.expects(:localize).never

    job.execute({ limit: 10 })
  end

  it "does nothing when ai_translation_enabled is disabled" do
    SiteSetting.ai_translation_enabled = false

    DiscourseAi::Translation::TagLocalizer.expects(:localize).never

    job.execute({ limit: 10 })
  end

  it "does nothing when no target languages are configured" do
    SiteSetting.content_localization_supported_locales = ""

    DiscourseAi::Translation::TagLocalizer.expects(:localize).never

    job.execute({ limit: 10 })
  end

  it "does nothing when no tags exist" do
    Tag.destroy_all

    DiscourseAi::Translation::TagLocalizer.expects(:localize).never

    job.execute({ limit: 10 })
  end

  it "skips translation when credits are unavailable" do
    DiscourseAi::Translation.expects(:credits_available_for_tag_localization?).returns(false)
    DiscourseAi::Translation::TagLocalizer.expects(:localize).never

    job.execute({ limit: 10 })
  end

  it "does nothing when the limit is zero" do
    DiscourseAi::Translation::TagLocalizer.expects(:localize).never

    expect { job.execute({}) }.to raise_error(Discourse::InvalidParameters, /limit/)
    job.execute({ limit: 0 })
  end

  it "translates tags to the configured locales" do
    tag = Fabricate(:tag, locale: "en")

    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag, "pt_BR", has_entries(short_text_llm_model: anything))
      .once
    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag, "zh_CN", has_entries(short_text_llm_model: anything))
      .once

    job.execute({ limit: 1 })
  end

  it "limits the number of tags" do
    SiteSetting.content_localization_supported_locales = "pt"

    6.times { Fabricate(:tag, locale: "en") }

    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(is_a(Tag), "pt", has_entries(short_text_llm_model: anything))
      .times(5)

    job.execute({ limit: 5 })
  end

  it "reaches tags beyond the limit when earlier ones are already localized" do
    Fabricate(:tag)
    Tag.update_all(locale: "en")
    localize_all_tags("pt_BR", "zh_CN")
    new_tag = Fabricate(:tag, locale: "en")

    DiscourseAi::Translation::TagLocalizer.expects(:localize).with(new_tag, "pt_BR", anything)
    DiscourseAi::Translation::TagLocalizer.expects(:localize).with(new_tag, "zh_CN", anything)

    job.execute({ limit: 1 })
  end

  it "skips tags that already have localizations" do
    tag = Fabricate(:tag, locale: "en")
    localize_all_tags("pt_BR", "zh_CN")

    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag, "pt_BR", has_entries(short_text_llm_model: anything))
      .never
    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag, "zh_CN", has_entries(short_text_llm_model: anything))
      .never

    job.execute({ limit: 10 })
  end

  it "retranslates existing localizations for a requested tag" do
    localize_all_tags("pt_BR", "zh_CN")
    tag = Fabricate(:tag, locale: "en", description: "Source description")
    localizations =
      %w[pt_BR zh_CN].map do |locale|
        Fabricate(
          :tag_localization,
          tag:,
          locale:,
          name: "old-name",
          description: "Old description",
        )
      end

    allow(DiscourseAi::Translation::ShortTextTranslator).to receive(:new) do |text:, **|
      translated = text == tag.name ? "new-name" : "New description"
      instance_double(DiscourseAi::Translation::ShortTextTranslator, translate: translated)
    end

    job.execute({ limit: 1, tag_id: tag.id, fields: ["description"], force: true })

    expect(
      TagLocalization.where(id: localizations.map(&:id)).pluck(:name, :description),
    ).to contain_exactly(["old-name", "New description"], ["old-name", "New description"])
  end

  it "clears existing localized descriptions when the source description is blank" do
    tag = Fabricate(:tag, locale: "en", description: "")
    localizations =
      %w[pt_BR zh_CN].map do |locale|
        Fabricate(
          :tag_localization,
          tag:,
          locale:,
          name: "old-name",
          description: "Old description",
        )
      end

    allow(DiscourseAi::Translation::ShortTextTranslator).to receive(:new)

    job.execute({ limit: 1, tag_id: tag.id, fields: ["description"], force: true })

    expect(
      TagLocalization.where(id: localizations.map(&:id)).pluck(:name, :description),
    ).to contain_exactly(["old-name", nil], ["old-name", nil])
    expect(DiscourseAi::Translation::ShortTextTranslator).not_to have_received(:new)
  end

  it "handles translation errors gracefully" do
    tag1 = Fabricate(:tag, name: "first-tag", locale: "en")

    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag1, "pt_BR", has_entries(short_text_llm_model: anything))
      .once
      .raises(StandardError.new("API error"))
    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag1, "zh_CN", has_entries(short_text_llm_model: anything))
      .once

    expect { job.execute({ limit: 10 }) }.not_to raise_error
  end

  it "skips creating localizations in the same language as the tag's locale" do
    tag = Fabricate(:tag, locale: "pt")

    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag, "pt", has_entries(short_text_llm_model: anything))
      .never
    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(tag, "zh_CN", has_entries(short_text_llm_model: anything))
      .once

    job.execute({ limit: 10 })
  end

  it "deletes existing localizations that match each tag's locale" do
    tag1 = Fabricate(:tag, locale: "pt")
    tag2 = Fabricate(:tag, locale: "zh_CN")
    Fabricate(:tag_localization, tag: tag1, locale: "pt")
    Fabricate(:tag_localization, tag: tag1, locale: "zh_CN")
    Fabricate(:tag_localization, tag: tag2, locale: "pt")
    Fabricate(:tag_localization, tag: tag2, locale: "zh_CN")

    DiscourseAi::Translation::TagLocalizer.expects(:localize).never
    job.execute({ limit: 1 })

    expect(TagLocalization.where(tag: tag1).pluck(:locale)).to eq(%w[zh_CN])
    expect(TagLocalization.where(tag: tag2).pluck(:locale)).to contain_exactly("pt", "zh_CN")

    DiscourseAi::Translation::TagLocalizer.stubs(:localize)
    job.execute({ limit: 1 })

    expect(TagLocalization.where(tag: tag2).pluck(:locale)).to eq(%w[pt])
  end

  it "doesn't process tags with nil locale" do
    nil_locale_tag = Fabricate(:tag, name: "no-locale", locale: nil)

    DiscourseAi::Translation::TagLocalizer
      .expects(:localize)
      .with(nil_locale_tag, any_parameters)
      .never

    job.execute({ limit: 10 })
  end
end
