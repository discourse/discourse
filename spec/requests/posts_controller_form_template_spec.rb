# frozen_string_literal: true

RSpec.describe PostsController do
  fab!(:user) { Fabricate(:user, trust_level: 2) }
  fab!(:category)
  fab!(:form_template) do
    Fabricate(
      :form_template,
      template: [
        {
          id: "description",
          type: "composer",
          attributes: {
            label: "Details",
          },
          validations: {
            required: true,
          },
        },
        { id: "confirmed", type: "checkbox", attributes: { label: "Confirmed" } },
      ].as_json.to_yaml,
    )
  end

  before do
    sign_in(user)
    category.form_templates << form_template
  end

  describe "#create" do
    it "previews and publishes an existing template with an unquoted yes field ID" do
      form_template.update!(template: <<~YAML)
        - type: input
          id: yes
          attributes:
            label: Details
      YAML
      answers = { "true" => "An answer from an existing template." }
      payload = { id: form_template.id, answers: }.to_json
      raw = "### Details\n#{answers.fetch("true")}"

      post "/form-templates/render.json",
           params: {
             category_id: category.id,
             form_template_data: payload,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body.fetch("raw")).to eq(raw)

      post "/posts.json",
           params: {
             title: "A topic from an existing template",
             category: category.id,
             form_template_data: payload,
           }
      expect(response.status).to eq(200)
      created = Post.find(response.parsed_body.fetch("id"))
      expect(created.raw).to eq(raw)
      expect(created.form_data.dig("definition", "fields", 0, "id")).to eq("true")
      expect(created.form_data.fetch("answers")).to eq(answers)
    end

    it "previews and publishes a multibyte answer within the post length limit" do
      description = "日本語" * 7_500
      answers = { "description" => description }
      payload = { id: form_template.id, answers: }.to_json
      raw = "### Details\n#{description}"

      post "/form-templates/render.json",
           params: {
             category_id: category.id,
             form_template_data: payload,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body.fetch("raw")).to eq(raw)

      post "/posts.json",
           params: {
             title: "A form with a Japanese answer",
             category: category.id,
             form_template_data: payload,
           }
      expect(response.status).to eq(200)
      created = Post.find(response.parsed_body.fetch("id"))
      expect(created.raw).to eq(raw)
      expect(created.form_data.fetch("answers")).to eq(answers)
    end

    it "renders structured answers on the server instead of trusting raw" do
      post "/posts.json",
           params: {
             title: "A session with structured answers",
             category: category.id,
             raw: "This client body must be ignored",
             form_template_data: {
               id: form_template.id,
               answers: {
                 description: "A sufficiently long **description**.",
                 confirmed: true,
               },
             }.to_json,
           }
      expect(response.status).to eq(200)
      created_post = Post.find(response.parsed_body["id"])
      expect(created_post.raw).to eq(
        "### Details\nA sufficiently long **description**.\n\n### Confirmed\non",
      )
      expect(created_post.cooked).to include("<strong>description</strong>")
    end

    it "logs submissions the output template fails to render" do
      form_template.update!(output_template: "{{ 1 | join }}")
      Discourse
        .expects(:warn_exception)
        .with do |_, env:, **|
          env[:form_template_id] == form_template.id && env[:category_id].to_i == category.id
        end
        .once

      post "/posts.json",
           params: {
             title: "A session the output template cannot render",
             category: category.id,
             form_template_data: {
               id: form_template.id,
               answers: {
                 description: "A sufficiently long description.",
               },
             }.to_json,
           }

      expect(response.status).to eq(422)
    end

    it "uses the configured output template" do
      form_template.update!(output_template: "## Session\n{{ answers.description }}")
      post "/posts.json",
           params: {
             title: "A session with a custom output",
             category: category.id,
             form_template_data: {
               id: form_template.id,
               answers: {
                 description: "A sufficiently long custom description.",
               },
             }.to_json,
           }
      expect(response.status).to eq(200)
      expect(Post.find(response.parsed_body["id"]).raw).to eq(
        "## Session\nA sufficiently long custom description.",
      )
    end

    it "rejects missing required answers even when a client provides raw" do
      expect do
        post "/posts.json",
             params: {
               title: "A session with missing required answers",
               category: category.id,
               raw: "A sufficiently long forged body to bypass validation.",
               form_template_data: { id: form_template.id, answers: {} }.to_json,
             }
      end.not_to change(Post, :count)
      expect(response.status).to eq(422)
    end

    it "runs normal content checks against the server-rendered body" do
      Fabricate(:watched_word, word: "forbiddenword", action: WatchedWord.actions[:block])
      expect do
        post "/posts.json",
             params: {
               title: "A session subject to normal content checks",
               category: category.id,
               raw: "A harmless client supplied body.",
               form_template_data: {
                 id: form_template.id,
                 answers: {
                   description: "A description containing forbiddenword.",
                 },
               }.to_json,
             }
      end.not_to change(Post, :count)
      expect(response.status).to eq(422)
    end
  end
end
