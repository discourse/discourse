# frozen_string_literal: true

RSpec.describe FormTemplate, type: :model do
  it "can't have duplicate names" do
    Fabricate(:form_template, name: "Bug Report", template: "- type: input\n  id: name")
    t = Fabricate.build(:form_template, name: "Bug Report", template: "- type: input\n  id: name")
    expect(t.save).to eq(false)
    t = Fabricate.build(:form_template, name: "Bug Report", template: "- type: input\n  id: name")
    expect(t.save).to eq(false)
    expect(t.errors.full_messages.first).to include(I18n.t("errors.messages.taken"))
    expect(described_class.count).to eq(1)
  end

  context "when length validations set in SiteSetting" do
    before do
      SiteSetting.max_form_template_content_length = 50
      SiteSetting.max_form_template_title_length = 5
    end

    it "can't exceed max title length" do
      t = Fabricate.build(:form_template, name: "Bug Report", template: "- type: input\n  id: name")
      expect(t.save).to eq(false)
      expect(t.errors.full_messages.first).to include(
        "Name #{I18n.t("errors.messages.too_long", count: SiteSetting.max_form_template_title_length)}",
      )
    end

    it "can't exceed max content length" do
      t =
        Fabricate.build(
          :form_template,
          name: "Bug",
          template: "- type: input\n  id: name-that-is-really-long-to-make-the-template-longer",
        )
      expect(t.save).to eq(false)
      expect(t.errors.full_messages.first).to include(
        "Template #{I18n.t("errors.messages.too_long", count: SiteSetting.max_form_template_content_length)}",
      )
    end

    it "updates validation limits when the site setting changes" do
      SiteSetting.max_form_template_content_length = 100
      SiteSetting.max_form_template_title_length = 100

      t =
        Fabricate.build(
          :form_template,
          name: "Bug Report",
          template: "- type: input\n  id: name-that-is-really-long-to-make-the-template-longer",
        )

      expect(t.save).to eq(true)
    end
  end

  it "can't have an invalid yaml template" do
    template = "- type: checkbox\nattributes; bad"
    t = Fabricate.build(:form_template, name: "Feature Request", template: template)
    expect(t.save).to eq(false)
    expect(t.errors.full_messages.first).to include(I18n.t("form_templates.errors.invalid_yaml"))
  end

  it "must have a supported type" do
    template = "- type: fancy\n  id: something"
    t = Fabricate.build(:form_template, name: "Fancy Template", template: template)
    expect(t.save).to eq(false)
    expect(t.errors.full_messages.first).to include(
      I18n.t(
        "form_templates.errors.invalid_type",
        type: "fancy",
        valid_types: FormTemplateYamlValidator::ALLOWED_TYPES.join(", "),
      ),
    )
  end

  it "must have a type property" do
    template = "- hello: world\n  id: something"
    t = Fabricate.build(:form_template, name: "Basic Template", template: template)
    expect(t.save).to eq(false)
    expect(t.errors.full_messages.first).to include(I18n.t("form_templates.errors.missing_type"))
  end

  it "must have a id property" do
    template = "- type: checkbox"
    t = Fabricate.build(:form_template, name: "Basic Template", template: template)
    expect(t.save).to eq(false)
    expect(t.errors.full_messages.first).to include(I18n.t("form_templates.errors.missing_id"))
  end

  describe "#process!" do
    fab!(:admin)
    fab!(:tag1, :tag)
    fab!(:tag2, :tag)
    fab!(:tag3, :tag)
    fab!(:tag4, :tag)
    fab!(:tag5, :tag)
    fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2, tag3]) }
    fab!(:tag_group2) { Fabricate(:tag_group, tags: [tag4, tag5]) }
    fab!(:synonym) { Fabricate(:tag, target_tag: tag1) }

    it "automatically adds tags choices, but no synonyms, to the template" do
      template = <<~YAML
        - type: tag-chooser
          id: tag-chooser
          tag_group: "#{tag_group.name}"
        - type: tag-chooser
          id: tag-chooser2
          tag_group: "#{tag_group2.name}"
          attributes:
            multiple: true
      YAML

      form_template = Fabricate(:form_template, template: template)
      guardian = Guardian.new(admin)

      form_template.process!(guardian)

      g1, g2 = YAML.safe_load(form_template.template)

      expect(g1["choices"]).to contain_exactly(
        { "id" => tag1.id, "name" => tag1.name },
        { "id" => tag2.id, "name" => tag2.name },
        { "id" => tag3.id, "name" => tag3.name },
      )
      expect(g2["attributes"]["tag_group"]).to eq(tag_group2.name)
      expect(g2["attributes"]["multiple"]).to eq(true)
      expect(g1["attributes"]["tag_group"]).to eq(tag_group.name)
    end
  end

  it "rejects output templates the renderer cannot parse" do
    template = Fabricate.build(:form_template, output_template: "{% if answers.name %}")

    expect(template).not_to be_valid
    expect(template.errors[:output_template]).to be_present
  end

  it "rejects output templates that would only fail once rendered, explaining why" do
    template =
      Fabricate.build(:form_template, output_template: "{% if answers.a = 1 %}x{% endif %}")

    expect(template).not_to be_valid
    expect(template.errors[:output_template].join).to include("(line 1): Unexpected character =")
  end

  it "uses a stable normalized locale match regardless of creation order" do
    template =
      Fabricate(
        :form_template,
        locale: "en",
        template: "- type: input\n  id: name\n  attributes:\n    label: Name\n",
      )
    traditional = Fabricate(:form_template_localization, form_template: template, locale: "zh_TW")
    simplified = Fabricate(:form_template_localization, form_template: template, locale: "zh_CN")

    expect(template.reload.get_localization("zh_HK", fallback: false)).to eq(simplified)
    expect(template.get_localization("zh_TW", fallback: false)).to eq(traditional)
  end

  it "drops translations of removed fields and choices and keeps edited and renamed texts for review" do
    template = Fabricate(:form_template, locale: "en", template: <<~YAML)
      - type: dropdown
        id: platform
        attributes:
          label: Platform
        choices: [PC, Mac]
      - type: input
        id: build
        attributes:
          label: Build
    YAML
    localization =
      Fabricate(
        :form_template_localization,
        form_template: template,
        translations: {
          "fields" => {
            "platform" => {
              "label" => {
                "text" => "Plateforme",
                "source" => "Platform",
              },
              "choices" => {
                "PC" => {
                  "text" => "Ordinateur",
                  "source" => "PC",
                },
              },
            },
            "build" => {
              "label" => {
                "text" => "Version",
                "source" => "Build",
              },
            },
          },
        },
      )

    template.assign_attributes(template: <<~YAML)
      - type: dropdown
        id: platform
        attributes:
          label: Gaming platform
        choices: [Windows PC, Mac]
    YAML
    expect(template.translation_removals).to eq("fr" => 1)

    template.save!

    expect(localization.reload.translations).to eq(
      "fields" => {
        "platform" => {
          "label" => {
            "text" => "Plateforme",
            "source" => "Platform",
          },
          "choices" => {
            "Windows PC" => {
              "text" => "Ordinateur",
              "source" => "PC",
            },
          },
        },
      },
    )

    template.update!(template: <<~YAML)
      - type: dropdown
        id: platform
        attributes:
          label: Gaming platform
        choices: [Mac]
    YAML
    expect(localization.reload.translations.dig("fields", "platform")).not_to have_key("choices")

    template.update!(template: "- type: checkbox\n  id: agree\n")
    expect(FormTemplateLocalization.exists?(localization.id)).to eq(false)
  end

  it "leaves an unset source locale unchanged when saving" do
    SiteSetting.default_locale = "es"
    template = Fabricate(:form_template)

    template.update!(name: "New name")

    expect(template.reload.locale).to be_nil
  end
end
