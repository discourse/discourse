# frozen_string_literal: true

RSpec.describe Admin::FormTemplatesController do
  fab!(:admin)
  fab!(:user)
  fab!(:form_template)

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: form-templates.list.json
      it "allows an administrator to create a form template" do
        get "/admin/customize/form-templates.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["form_templates"]).to be_present
      end
    end

    context "when logged in as a non-admin user" do
      before { sign_in(user) }

      # parity: form-templates.access.admin-only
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

      # parity: form-templates.disabled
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

  describe "#edit" do
    # parity: form-templates.edit.page
    it "serves the app shell for any id, while the JSON route checks the template exists" do
      sign_in(admin)

      get "/admin/customize/form-templates/0/edit"
      expect(response.status).to eq(200)

      get "/admin/customize/form-templates/#{form_template.id}/edit.json"
      expect(response.status).to eq(204)

      get "/admin/customize/form-templates/0/edit.json"
      expect(response.status).to eq(404)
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
        expect(response.status).to eq(200)
        created = FormTemplate.find(response.parsed_body["form_template"]["id"])
        expect(created.output_template).to eq(output)
        expect(response.parsed_body["form_template"]["output_template"]).to eq(output)
      end

      # parity: form-templates.create
      it "creates a form template" do
        expect {
          post "/admin/customize/form-templates.json",
               params: {
                 name: "Bug Reports",
                 template:
                   "- type: input\n  id: website\n  attributes:\n    label: Website or apps\n    description: |\n      Which website or app were you using when the bug happened?\n    placeholder: |\n      e.g. website URL, name of the app\n    validations:\n      required: true",
               }

          expect(response.status).to eq(200)
        }.to change(FormTemplate, :count).by(1)
      end
    end

    context "when logged in as a non-admin user" do
      before { sign_in(user) }

      # parity: form-templates.create.access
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

      # parity: form-templates.update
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

      it "asks for confirmation before a change removes translations" do
        localization = Fabricate(:form_template_localization)
        template = localization.form_template
        params = { name: template.name, template: "- type: checkbox\n  id: agree" }

        put "/admin/customize/form-templates/#{template.id}.json",
            params: params.merge(template: "- type: input\n  id: [broken")

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].join).to include(
          I18n.t("form_templates.errors.invalid_yaml"),
        )

        put "/admin/customize/form-templates/#{template.id}.json", params: params

        expect(response.status).to eq(409)
        expect(response.parsed_body["translation_removals"]).to eq("fr" => 1)
        expect(template.reload.template).not_to eq(params[:template])

        put "/admin/customize/form-templates/#{template.id}.json",
            params: params.merge(confirm_translation_removal: true)

        expect(response.status).to eq(200)
        expect(template.reload.template).to eq(params[:template])
        expect(FormTemplateLocalization.exists?(localization.id)).to eq(false)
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

      # parity: form-templates.destroy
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

      # parity: form-templates.preview.json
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

  context "with content localization enabled" do
    fab!(:french_admin) { Fabricate(:admin, locale: "fr") }
    fab!(:french_localization, :form_template_localization)

    before do
      SiteSetting.content_localization_enabled = true
      sign_in(french_admin)
    end

    it "previews a saved template in its source language" do
      template = french_localization.form_template
      french_localization.update!(
        translations:
          french_localization.translations.merge(
            "name" => {
              "text" => "Rapport",
              "source" => template.name,
            },
          ),
      )

      get "/admin/customize/form-templates/preview.json", params: { id: template.id }

      expect(response.status).to eq(200)
      served = response.parsed_body.fetch("form_template")
      expect(served.keys).to contain_exactly("id", "name", "template")
      expect(served["name"]).to eq(template.name)
      expect(YAML.safe_load(served["template"])[0]["attributes"]["label"]).to eq("Name")
    end
  end
end
