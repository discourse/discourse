# frozen_string_literal: true

RSpec.describe Admin::FormTemplatesController do
  fab!(:admin)
  fab!(:user)
  fab!(:form_template)

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "allows an administrator to create a form template" do
        get "/admin/customize/form-templates.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["form_templates"]).to be_present
      end
    end

    context "when logged in as a non-admin user" do
      before { sign_in(user) }

      it "forbids a non-administrator from creating a form template" do
        get "/admin/customize/form-templates.json"

        expect(response.status).to eq(404)
      end
    end

    context "when experimental form templates is disabled" do
      before do
        sign_in(admin)
        SiteSetting.enable_form_templates = false
      end

      it "rejects an invalid form template" do
        get "/admin/customize/form-templates.json"

        expect(response.status).to eq(403)
      end
    end
  end

  describe "#show" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "allows an administrator to update a form template" do
        get "/admin/customize/form-templates/#{form_template.id}.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        current_template = json["form_template"]
        expect(current_template["id"]).to eq(form_template.id)
        expect(current_template["name"]).to eq(form_template.name)
        expect(current_template["template"]).to eq(form_template.template)
      end
    end
  end

  describe "#create" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "saves an optional output template and returns it to administrators" do
        output = "## Report\n{{ answers.name }}"
        post "/admin/customize/form-templates.json",
             params: {
               name: "Custom output",
               template: form_template.template,
               output_template: output,
             }
        expect(response.status).to eq(201)
        created = FormTemplate.find(response.parsed_body["form_template"]["id"])
        expect(created.output_template).to eq(output)
        expect(response.parsed_body["form_template"]["output_template"]).to eq(output)
      end

      it "creates a form template" do
        expect {
          post "/admin/customize/form-templates.json",
               params: {
                 name: "Bug Reports",
                 template:
                   "- type: input\n  id: website\n  attributes:\n    label: Website or apps\n    description: |\n      Which website or app were you using when the bug happened?\n    placeholder: |\n      e.g. website URL, name of the app\n    validations:\n      required: true",
               }

          expect(response.status).to eq(201)
        }.to change(FormTemplate, :count).by(1)
      end
    end

    context "when logged in as a non-admin user" do
      before { sign_in(user) }

      it "prevents creation with a 404 response" do
        expect do
          post "/admin/customize/form-templates.json",
               params: {
                 name: "Feature Requests",
                 template:
                   " type: checkbox\n  choices:\n    - \"Option 1\"\n    - \"Option 2\"\n    - \"Option 3\"\n  attributes:\n    label: \"Enter question here\"\n    description: \"Enter description here\"\n    validations:\n      required: true\n- type: input\n  attributes:\n    label: \"Enter input label here\"\n    description: \"Enter input description here\"\n    placeholder: \"Enter input placeholder here\"\n    validations:\n      required: true",
               }
        end.not_to change { FormTemplate.count }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#update" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "preserves output templates when older clients omit the parameter and allows clearing them" do
        output = "{{ answers.name }}"
        form_template.update!(output_template: output)
        attributes = { name: form_template.name, template: form_template.template }

        put "/admin/customize/form-templates/#{form_template.id}.json", params: attributes
        expect(response.status).to eq(200)
        expect(form_template.reload.output_template).to eq(output)

        put "/admin/customize/form-templates/#{form_template.id}.json",
            params: attributes.merge(output_template: "")
        expect(response.status).to eq(200)
        expect(form_template.reload.output_template).to eq("")
      end

      it "updates a form template" do
        put "/admin/customize/form-templates/#{form_template.id}.json",
            params: {
              id: form_template.id,
              name: "Bugs",
              template: "- type: checkbox\n  id: checkbox",
            }

        expect(response.status).to eq(200)
        form_template.reload
        expect(form_template.name).to eq("Bugs")
        expect(form_template.template).to eq("- type: checkbox\n  id: checkbox")
      end
    end

    context "when logged in as a non-admin user" do
      before { sign_in(user) }

      it "prevents update with a 404 response" do
        form_template.reload
        original_name = form_template.name

        put "/admin/customize/form-templates/#{form_template.id}.json",
            params: {
              name: "Updated Template",
              template: "New yaml: true",
            }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))

        form_template.reload
        expect(form_template.name).to eq(original_name)
      end
    end
  end

  describe "#destroy" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "deletes a form template" do
        expect {
          delete "/admin/customize/form-templates/#{form_template.id}.json"
          expect(response.status).to eq(200)
        }.to change(FormTemplate, :count).by(-1)
      end
    end

    context "when logged in as a non-admin user" do
      before { sign_in(user) }

      it "prevents deletion with a 404 response" do
        expect do
          delete "/admin/customize/form-templates/#{form_template.id}.json"
        end.not_to change { FormTemplate.count }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#preview" do
    fab!(:tag1, :tag)
    fab!(:tag2, :tag)
    fab!(:tag3, :tag)
    fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2, tag3]) }
    let!(:form_template_valid) { <<~YAML }
        - type: tag-chooser
          id: tag-chooser
          tag_group: "#{tag_group.name}"
          attributes:
            none_label: "Select an item"
            label: "Enter label here"
            multiple: true
      YAML
    let!(:form_template_invalid) { <<~YAML }
        - type: input
          id: dumplicated
          attributes:
            label: "label"
            placeholder: "placeholder"
        - type: input
          id: dumplicated
          attributes:
            label: "label"
            placeholder: "placeholder"
      YAML

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "processes a valid template" do
        get "/admin/customize/form-templates/preview.json",
            params: {
              name: "test",
              template: form_template_valid,
            }

        expect(response.status).to eq(200)
        processed_tag_group =
          YAML.safe_load(response.parsed_body["form_template"]["template"]).first
        expect(processed_tag_group["choices"]).to contain_exactly(
          { "id" => tag1.id, "name" => tag1.name },
          { "id" => tag2.id, "name" => tag2.name },
          { "id" => tag3.id, "name" => tag3.name },
        )
      end

      it "previews an unchanged template whose tag group was deleted" do
        template = Fabricate(:form_template, template: form_template_valid)
        tag_group.destroy!

        get "/admin/customize/form-templates/preview.json",
            params: {
              id: template.id,
              name: template.name,
              template: template.template,
            }

        expect(response.status).to eq(200)
        expect(
          YAML.safe_load(response.parsed_body.dig("form_template", "template")).first["choices"],
        ).to eq([])
      end

      it "rejects invalid templates" do
        get "/admin/customize/form-templates/preview.json",
            params: {
              name: "test",
              template: form_template_invalid,
            }

        expect(response.status).to eq(422)
      end

      it "previews a saved template by id without putting YAML in the query string" do
        template = Fabricate(:form_template, template: form_template_valid)

        get "/admin/customize/form-templates/preview.json", params: { id: template.id }

        expect(response.status).to eq(200)
        processed_tag_group =
          YAML.safe_load(response.parsed_body.dig("form_template", "template")).first
        expect(processed_tag_group["choices"]).to contain_exactly(
          { "id" => tag1.id, "name" => tag1.name },
          { "id" => tag2.id, "name" => tag2.name },
          { "id" => tag3.id, "name" => tag3.name },
        )
      end

      it "previews a saved template by id when its tag group was deleted" do
        template = Fabricate(:form_template, template: form_template_valid)
        tag_group.destroy!

        get "/admin/customize/form-templates/preview.json", params: { id: template.id }

        expect(response.status).to eq(200)
        expect(
          YAML.safe_load(response.parsed_body.dig("form_template", "template")).first["choices"],
        ).to eq([])
      end

      it "returns 404 when previewing an unknown template id" do
        get "/admin/customize/form-templates/preview.json", params: { id: -1 }

        expect(response.status).to eq(404)
      end

      it "still requires name when template is passed alongside id" do
        template = Fabricate(:form_template, template: form_template_valid)

        get "/admin/customize/form-templates/preview.json",
            params: {
              id: template.id,
              template: form_template_valid,
            }

        expect(response.status).to eq(400)
      end
    end
  end

  describe "content localization" do
    fab!(:french_admin) { Fabricate(:admin, locale: "fr") }
    fab!(:moderator)
    fab!(:english_template) do
      Fabricate(
        :form_template,
        name: "Bug Report",
        locale: "en",
        template: "- type: input\n  id: summary\n  attributes:\n    label: Summary\n",
      )
    end
    fab!(:french_localization) do
      Fabricate(
        :form_template_localization,
        form_template: english_template,
        translations: {
          "summary" => {
            "label" => "Résumé",
          },
        },
      )
    end

    let(:base_path) { "/admin/customize/form-templates" }
    let(:edit_path) { "#{base_path}/#{english_template.id}.json" }
    let(:translations) { { "summary" => { "label" => "Zusammenfassung" } } }

    before do
      SiteSetting.content_localization_enabled = true
      sign_in(french_admin)
    end

    it "includes raw localization rows only on the authorized edit response" do
      get edit_path

      expect(response.status).to eq(200)
      expect(response.parsed_body.fetch("form_template")).to eq(
        english_template.slice(:id, :name, :template, :output_template, :locale).merge(
          "localizations" => [french_localization.slice(:id, :locale, :translations)],
        ),
      )

      queries = track_sql_queries { get "#{base_path}.json" }

      expect(response.status).to eq(200)
      listed =
        response.parsed_body.fetch("form_templates").find { |row| row["id"] == english_template.id }
      expect(listed).not_to have_key("localizations")
      expect(queries.grep(/form_template_localizations/)).to be_empty
    end

    it "restricts editor reads and writes to administrators" do
      sign_in(moderator)

      get edit_path
      expect(response.status).to eq(404)

      put edit_path, params: { locale: "de" }, as: :json
      expect(response.status).to eq(404)
      expect(english_template.reload.locale).to eq("en")
    end

    it "creates a template and its translations using an explicit source language" do
      post "#{base_path}.json",
           params: {
             name: "Feature Request",
             template: english_template.template,
             locale: "en",
             localizations: [{ locale: "de", translations: }],
           },
           as: :json

      expect(response.status).to eq(201)
      expect(response.parsed_body.fetch("form_template").keys).to contain_exactly(
        "id",
        "name",
        "locale",
        "template",
        "output_template",
      )
      created = FormTemplate.find(response.parsed_body.dig("form_template", "id"))
      expect(created.locale).to eq("en")
      expect(created.localizations.pluck(:locale, :translations)).to eq([["de", translations]])
    end

    it "only assigns a source language to an existing legacy form when requested" do
      legacy_path = "#{base_path}/#{form_template.id}.json"
      get legacy_path
      expect(response.parsed_body.fetch("form_template")).to include(
        "locale" => nil,
        "localizations" => [],
      )

      put legacy_path, params: { name: "Legacy form" }, as: :json
      expect(response.status).to eq(200)
      expect(form_template.reload.locale).to be_nil

      put legacy_path, params: { locale: "fr" }, as: :json
      expect(response.status).to eq(200)
      expect(form_template.reload.locale).to eq("fr")
    end

    it "rolls back creation when translations are submitted without a known source language" do
      expect do
        post "#{base_path}.json",
             params: {
               name: "Feature Request",
               template: english_template.template,
               localizations: [{ locale: "de", translations: }],
             },
             as: :json
      end.not_to change(FormTemplate, :count)

      expect(response.status).to eq(422)
      expect(response.parsed_body.fetch("errors").join).to include(
        I18n.t("form_templates.errors.source_locale_required"),
      )
    end

    it "upserts rows by id and preserves omitted rows until explicitly deleted" do
      put edit_path, params: { localizations: [{ locale: "de", translations: }] }, as: :json
      expect(response.status).to eq(200)
      german = english_template.localizations.find_by!(locale: "de")
      expect(german.translations).to eq(translations)

      put edit_path, params: { localizations: [] }, as: :json
      expect(response.status).to eq(200)
      expect(english_template.reload.localizations.pluck(:id)).to contain_exactly(
        french_localization.id,
        german.id,
      )

      updated = { "summary" => { "label" => "Aperçu" } }
      put edit_path,
          params: {
            localizations: [
              { id: french_localization.id, locale: "fr", translations: updated },
              { id: german.id, _destroy: true },
            ],
          },
          as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body.fetch("form_template")).not_to have_key("localizations")
      expect(english_template.reload.localizations.pluck(:id, :translations)).to eq(
        [[french_localization.id, updated]],
      )
    end

    it "requires a colliding translation to be removed in the same request when changing source language" do
      put edit_path, params: { locale: "fr" }, as: :json
      expect(response.status).to eq(422)
      expect(english_template.reload.locale).to eq("en")

      put edit_path,
          params: {
            locale: "fr",
            localizations: [{ id: french_localization.id, _destroy: true }],
          },
          as: :json
      expect(response.status).to eq(200)
      expect(english_template.reload.locale).to eq("fr")
      expect(english_template.localizations).to be_empty
    end

    it "allows clearing the source language only when the same request removes every translation" do
      put edit_path, params: { name: "Changed name", locale: nil }, as: :json

      expect(response.status).to eq(422)
      expect(english_template.reload).to have_attributes(name: "Bug Report", locale: "en")
      expect(english_template.localizations.pluck(:id)).to eq([french_localization.id])

      put edit_path,
          params: {
            locale: nil,
            localizations: [{ id: french_localization.id, _destroy: true }],
          },
          as: :json

      expect(response.status).to eq(200)
      expect(english_template.reload.locale).to be_nil
      expect(english_template.localizations).to be_empty
    end

    it "preserves stale copy on a source edit and identifies the invalid path until it is repaired" do
      put edit_path,
          params: {
            template: "- type: dropdown\n  id: priority\n  choices: [High, Low]\n",
          },
          as: :json

      expect(response.status).to eq(200)
      expect(french_localization.reload.translations).to eq("summary" => { "label" => "Résumé" })

      update = {
        id: french_localization.id,
        locale: "fr",
        translations: {
          priority: {
            choices: {
              Old: "Ancienne",
            },
          },
        },
      }
      put edit_path, params: { localizations: [update] }, as: :json

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].join).to include("fr", '"priority"."choices"."Old"')
      expect(french_localization.reload.translations).to eq("summary" => { "label" => "Résumé" })

      update[:translations] = { priority: { choices: { High: "Élevée" } } }
      put edit_path, params: { localizations: [update] }, as: :json

      expect(response.status).to eq(200)
      expect(french_localization.reload.translations).to eq(
        "priority" => {
          "choices" => {
            "High" => "Élevée",
          },
        },
      )
    end

    it "rejects malformed and duplicate deltas without changing the source or stored rows" do
      [
        { locale: [] },
        { localizations: { locale: "de", translations: } },
        { localizations: ["not an object"] },
        { localizations: [nil] },
        { localizations: [{ locale: "de", translations: [] }] },
        { localizations: [{ id: [], locale: "de", translations: }] },
        { localizations: [{ id: french_localization.id, _destroy: "true" }] },
        { localizations: [{ id: french_localization.id, _destroy: true, locale: "fr" }] },
        { localizations: [{ locale: "de", translations: }, { locale: "de", translations: }] },
        {
          localizations: [
            { id: french_localization.id, _destroy: true },
            { id: french_localization.id.to_s, locale: "es", translations: },
          ],
        },
      ].each do |bad_params|
        put edit_path, params: { name: "Changed" }.merge(bad_params), as: :json
        expect(response.status).to eq(400)
      end

      expect(english_template.reload.name).to eq("Bug Report")
      expect(english_template.localizations.pluck(:id)).to eq([french_localization.id])
    end

    it "rolls back source edits and earlier localization operations when a later upsert is invalid" do
      put edit_path,
          params: {
            name: "Changed",
            localizations: [
              { id: french_localization.id, _destroy: true },
              { locale: "de", translations: },
              { locale: "es", translations: { "summary" => { "required" => "true" } } },
            ],
          },
          as: :json

      expect(response.status).to eq(422)
      expect(english_template.reload.name).to eq("Bug Report")
      expect(english_template.localizations.pluck(:id)).to eq([french_localization.id])
    end

    it "rejects upserts that reuse a stored locale without its id" do
      put edit_path,
          params: {
            name: "Changed",
            localizations: [{ locale: "fr", translations: }],
          },
          as: :json

      expect(response.status).to eq(422)
      expect(english_template.reload.name).to eq("Bug Report")
      expect(english_template.localizations.pluck(:id)).to eq([french_localization.id])
    end

    it "rejects localization ids belonging to another form template" do
      put "#{base_path}/#{form_template.id}.json",
          params: {
            locale: "en",
            localizations: [{ id: french_localization.id, _destroy: true }],
          },
          as: :json

      expect(response.status).to eq(404)
      expect(form_template.reload.locale).to be_nil
      expect(french_localization.reload.form_template_id).to eq(english_template.id)
    end

    it "ignores localization params when disabled and hides stored rows from the editor" do
      SiteSetting.content_localization_enabled = false
      put edit_path,
          params: {
            locale: "de",
            localizations: [{ id: french_localization.id, _destroy: true }],
          },
          as: :json

      expect(response.status).to eq(200)
      expect(english_template.reload.locale).to eq("en")
      expect(english_template.localizations.pluck(:id)).to eq([french_localization.id])

      get edit_path
      expect(response.parsed_body.fetch("form_template")).not_to have_key("localizations")
    end

    it "previews the edited source YAML using the public response shape without localization" do
      get "#{base_path}/preview.json",
          params: {
            id: english_template.id,
            name: english_template.name,
            template: "- type: input\n  id: summary\n  attributes:\n    label: Subject line\n",
          }

      expect(response.status).to eq(200)
      served = response.parsed_body.fetch("form_template")
      expect(served.keys).to contain_exactly("id", "name", "template")
      expect(YAML.safe_load(served["template"])[0]["attributes"]["label"]).to eq("Subject line")
      expect(english_template.reload.template).to include("label: Summary")
    end

    it "previews a saved template by id without localization" do
      get "#{base_path}/preview.json", params: { id: english_template.id }

      expect(response.status).to eq(200)
      served = response.parsed_body.fetch("form_template")
      expect(served.keys).to contain_exactly("id", "name", "template")
      expect(YAML.safe_load(served["template"])[0]["attributes"]["label"]).to eq("Summary")
    end

    it "relabels and swaps existing localization locales in a single request and rolls back on failure" do
      german_localization =
        Fabricate(
          :form_template_localization,
          form_template: english_template,
          locale: "de",
          translations:,
        )

      put edit_path,
          params: {
            localizations: [
              { id: german_localization.id, locale: "fr", translations: },
              {
                id: french_localization.id,
                locale: "es",
                translations: french_localization.translations,
              },
            ],
          },
          as: :json

      expect(response.status).to eq(200)
      expect(german_localization.reload.locale).to eq("fr")
      expect(french_localization.reload.locale).to eq("es")

      put edit_path,
          params: {
            localizations: [
              { id: german_localization.id, locale: "es", translations: },
              {
                id: french_localization.id,
                locale: "fr",
                translations: french_localization.translations,
              },
            ],
          },
          as: :json

      expect(response.status).to eq(200)
      expect(german_localization.reload.locale).to eq("es")
      expect(french_localization.reload.locale).to eq("fr")

      put edit_path,
          params: {
            localizations: [
              { id: german_localization.id, locale: "fr", translations: },
              { id: french_localization.id, locale: "es", translations: { "unknown" => {} } },
            ],
          },
          as: :json

      expect(response.status).to eq(422)
      expect(german_localization.reload.locale).to eq("es")
      expect(french_localization.reload.locale).to eq("fr")
    end

    it "rejects empty translation objects" do
      put edit_path,
          params: {
            localizations: [{ id: french_localization.id, locale: "fr", translations: {} }],
          },
          as: :json

      expect(response.status).to eq(422)
      expect(french_localization.reload.translations).to eq("summary" => { "label" => "Résumé" })
    end
  end
end
