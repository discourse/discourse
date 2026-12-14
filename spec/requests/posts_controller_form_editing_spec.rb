# frozen_string_literal: true

RSpec.describe PostsController do
  fab!(:user) { Fabricate(:user, trust_level: 2) }
  fab!(:category)
  fab!(:form_template) do
    Fabricate(
      :form_template,
      template: [
        { id: "description", type: "input", validations: { required: true } },
        { id: "confirmed", type: "checkbox" },
      ].as_json.to_yaml,
      output_template: "## Invitation\n{{ answers.description }}",
    )
  end
  let(:answers) { { "description" => "A sufficiently long description.", "confirmed" => false } }
  let(:submission) { FormTemplate::Submission.from_template(form_template, answers:) }
  let(:form_post) do
    Fabricate(:post, user:, raw: submission.render, form_data: submission.to_h, post_number: 1)
  end

  before { sign_in(user) }

  it "asks for shorter answers when the submission exceeds the size cap" do
    category.form_templates << form_template
    form_template.update!(output_template: "An invitation with omitted answers.")
    oversized =
      answers.merge("description" => "x" * (FormTemplate::Submission::ANSWER_OVERHEAD_LIMIT + 100))
    message = I18n.t("form_templates.submission_too_large")

    expect do
      post "/posts.json",
           params: {
             title: "A form that is too large to keep",
             category: category.id,
             form_template_data: { id: form_template.id, answers: oversized }.to_json,
           }
    end.not_to change(Post, :count)
    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"]).to eq([message])

    put "/posts/#{form_post.id}.json",
        params: {
          post: {
            form_template_data: { answers: oversized }.to_json,
          },
        }
    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"]).to eq([message])
    expect(form_post.reload.form_submission.answers).to eq(answers)
  end

  it "requires complete answers when editing" do
    put "/posts/#{form_post.id}.json",
        params: {
          post: {
            form_template_data: { answers: answers.merge("description" => "") }.to_json,
          },
        }
    expect(response.status).to eq(422)
    expect(form_post.reload.form_submission.answers).to eq(answers)
  end

  describe "#create" do
    it "preserves form state through queued approval" do
      category.form_templates << form_template
      category.update!(require_topic_approval: true)
      post "/posts.json",
           params: {
             title: "A form awaiting approval",
             category: category.id,
             form_template_data: { id: form_template.id, answers: }.to_json,
           }
      expect(response.status).to eq(200)
      reviewable = ReviewableQueuedPost.last
      expect(reviewable.payload["form_data"]).to eq(submission.to_h)
      result = reviewable.perform(Fabricate(:admin), :approve_post)
      expect(result.success?).to eq(true)
      expect(result.created_post.form_data).to eq(submission.to_h)
    end

    it "persists the server definition and typed answers" do
      category.form_templates << form_template
      post "/posts.json",
           params: {
             title: "A topic with a saved form",
             category: category.id,
             form_template_data: { id: form_template.id, answers:, definition: {} }.to_json,
           }

      expect(response.status).to eq(200)
      created = Post.find(response.parsed_body["id"])
      expect(created.form_data).to eq(submission.to_h)
    end
  end

  describe "#show" do
    it "keeps answers out of generic raw responses even for the system user" do
      json =
        PostSerializer.new(
          form_post,
          scope: Discourse.system_user.guardian,
          root: false,
          add_raw: true,
        ).as_json
      expect(json[:raw]).to eq(form_post.raw)
      expect(json).not_to have_key(:form_submission)
    end

    it "exposes editable state only to an authorized editor" do
      get "/posts/#{form_post.id}.json"
      expect(response.parsed_body["form_submission"]).to eq(
        submission.editor_data(guardian: user.guardian).as_json,
      )

      sign_in(Fabricate(:user))
      get "/posts/#{form_post.id}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body).not_to have_key("form_submission")
    end

    it "keeps saved answers from editors who are neither the author nor staff" do
      sign_in(Fabricate(:trust_level_4))
      get "/posts/#{form_post.id}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["can_edit"]).to eq(true)
      expect(response.parsed_body).not_to have_key("form_submission")

      sign_in(Fabricate(:moderator))
      get "/posts/#{form_post.id}.json"
      expect(response.parsed_body).to have_key("form_submission")
    end
  end

  describe "#update" do
    it "rejects the form revision if the topic title changed before saving" do
      sign_in(Fabricate(:admin))
      title = form_post.topic.title
      put "/posts/#{form_post.id}.json",
          params: {
            title: "My proposed title",
            original_title: "A stale title",
            post: {
              form_template_data: { answers: answers.merge("confirmed" => true) }.to_json,
              original_form_digest: submission.digest,
            },
          },
          as: :json

      expect(response.status).to eq(409)
      expect(form_post.reload.form_submission.answers).to eq(answers)
      expect(form_post.topic.title).to eq(title)
    end

    it "commits tags with answers and leaves both alone on a stale save" do
      SiteSetting.tagging_enabled = true
      tag = Fabricate(:tag)
      sign_in(Fabricate(:admin))
      payload = { answers: answers.merge("confirmed" => true) }.to_json
      params = {
        post: {
          form_template_data: payload,
          original_form_digest: submission.digest,
        },
        tags: [{ id: tag.id, name: tag.name }],
      }
      put "/posts/#{form_post.id}.json", params: params, as: :json
      expect(response.status).to eq(200)
      expect(form_post.topic.reload.tags).to contain_exactly(tag)
      expect(form_post.reload.form_submission.answers["confirmed"]).to be(true)
      put "/posts/#{form_post.id}.json", params: params.merge(tags: []), as: :json
      expect(response.status).to eq(409)
      expect(form_post.topic.reload.tags).to contain_exactly(tag)

      params[:post][:original_form_digest] = form_post.form_submission.digest
      put "/posts/#{form_post.id}.json",
          params: params.merge(tags: [], original_tags: params[:tags]),
          as: :json
      expect(response.status).to eq(200)
      expect(form_post.topic.reload.tags).to be_empty
    end

    it "uses the saved definition after template deletion" do
      form_template.destroy!
      changed = answers.merge("description" => "A revised sufficiently long description.")
      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              form_template_data: { answers: changed }.to_json,
              original_text: form_post.raw,
            },
          }
      expect(response.status).to eq(200)
      expect(form_post.reload.raw).to eq("## Invitation\nA revised sufficiently long description.")
      expect(form_post.form_submission.answers).to eq(changed)
    end

    it "detects conflicting edits to answers the output template omits" do
      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              form_template_data: { answers: answers.merge("confirmed" => true) }.to_json,
              original_text: form_post.raw,
              original_form_answers: answers.to_json,
            },
          }
      expect(response.status).to eq(200)
      expect(form_post.reload.form_submission.answers["confirmed"]).to eq(true)

      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              form_template_data: { answers: }.to_json,
              original_text: form_post.raw,
              original_form_answers: answers.to_json,
            },
          }
      expect(response.status).to eq(409)
      expect(form_post.reload.form_submission.answers["confirmed"]).to eq(true)
    end

    it "rejects form edits from editors who are neither the author nor staff" do
      sign_in(Fabricate(:trust_level_4))
      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              form_template_data: { answers: answers.merge("confirmed" => true) }.to_json,
              original_text: form_post.raw,
            },
          }
      expect(response.status).to eq(403)
      expect(form_post.reload.form_submission.answers["confirmed"]).to eq(false)

      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              raw: form_post.raw,
              original_text: form_post.raw,
              original_form_answers: answers.to_json,
            },
          }
      expect(response.status).to eq(403)
    end

    it "falls back to markdown editing after a raw-only edit" do
      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              raw: "An unrelated replacement of the form.",
            },
          }
      expect(response.status).to eq(200)
      expect(form_post.reload.raw).to eq("An unrelated replacement of the form.")
      expect(form_post.form_submission).to be_nil

      get "/posts/#{form_post.id}.json"
      expect(response.parsed_body).not_to have_key("form_submission")

      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              form_template_data: { answers: }.to_json,
              original_text: submission.render,
            },
          }
      expect(response.status).to eq(409)

      put "/posts/#{form_post.id}.json",
          params: {
            post: {
              form_template_data: { answers: }.to_json,
            },
          }
      expect(response.status).to eq(200)
      expect(form_post.reload.form_submission.answers).to eq(answers)
    end
  end

  describe "#revert" do
    it "preserves the recorded Markdown when the post already matches it" do
      manual = "A manual edit with independent content."
      changed =
        submission.with_answers(answers.merge("description" => "A later submitted description."))
      [
        { raw: manual },
        { raw: changed.render, form_data: changed.to_h },
        { raw: manual },
      ].each do |changes|
        PostRevisor.new(form_post.reload).revise!(user, changes, force_new_version: true)
      end

      sign_in(Fabricate(:admin))
      put "/posts/#{form_post.id}/revisions/3/revert.json"
      expect(response.status).to eq(200)
      expect(form_post.reload.raw).to eq(manual)
      expect(form_post.form_data).to eq(submission.to_h)
    end

    it "keeps the previous owner's answers out of a transferred post, including after a revert" do
      admin = Fabricate(:admin)
      new_owner = Fabricate(:user)
      changed = submission.with_answers(answers.merge("description" => "Updated invitation."))
      PostRevisor.new(form_post).revise!(
        user,
        { raw: changed.render, form_data: changed.to_h },
        force_new_version: true,
      )

      form_post.set_owner(new_owner, admin)
      expect(form_post.reload.user_id).to eq(new_owner.id)
      expect(form_post.raw).to eq(changed.render)
      expect(form_post.form_data).to be_nil

      sign_in(admin)
      get "/posts/#{form_post.id}.json", params: { version: 1 }
      expect(response.status).to eq(200)
      expect(response.parsed_body).not_to have_key("form_submission")

      put "/posts/#{form_post.id}/revisions/2/revert.json"
      expect(response.status).to eq(200)
      expect(form_post.reload.raw).to eq(submission.render)
      expect(form_post.form_data).to be_nil
    end

    it "reverts a change to an answer the output template omits" do
      changed = submission.with_answers(answers.merge("confirmed" => true))
      PostRevisor.new(form_post).revise!(
        user,
        { raw: changed.render, form_data: changed.to_h },
        force_new_version: true,
      )
      expect(form_post.reload.form_submission.answers["confirmed"]).to eq(true)
      form_post.update!(wiki: true)
      sign_in(Fabricate(:trust_level_4))
      put "/posts/#{form_post.id}/revisions/2/revert.json"
      expect(response.status).to eq(404)
      expect(form_post.reload.form_submission.answers["confirmed"]).to eq(true)

      sign_in(Fabricate(:admin))
      put "/posts/#{form_post.id}/revisions/2/revert.json"
      expect(response.status).to eq(200)
      expect(form_post.reload.form_submission.answers).to eq(answers)
    end

    it "preserves a Markdown rewrite when reverting an answer-only revision" do
      changed = submission.with_answers(answers.merge("confirmed" => true))
      PostRevisor.new(form_post).revise!(user, { form_data: changed.to_h }, force_new_version: true)
      form_post.update_columns(raw: "A rewritten mention of @renamed.")

      sign_in(Fabricate(:admin))
      put "/posts/#{form_post.id}/revisions/2/revert.json"
      expect(response.status).to eq(200)
      expect(form_post.reload.raw).to eq("A rewritten mention of @renamed.")
      expect(form_post.form_data).to eq(submission.to_h)
    end

    it "re-renders the text when reverting an answer-only revision from the middle of the history" do
      confirmed = submission.with_answers(answers.merge("confirmed" => true))
      PostRevisor.new(form_post).revise!(
        user,
        { raw: confirmed.render, form_data: confirmed.to_h },
        force_new_version: true,
      )
      described = confirmed.with_answers(confirmed.answers.merge("description" => "A later one."))
      PostRevisor.new(form_post).revise!(
        user,
        { raw: described.render, form_data: described.to_h },
        force_new_version: true,
      )
      expect(form_post.reload.version).to eq(3)

      sign_in(Fabricate(:admin))
      put "/posts/#{form_post.id}/revisions/2/revert.json"
      expect(response.status).to eq(200)
      expect(form_post.reload.raw).to eq(submission.render)
      expect(form_post.form_submission.answers).to eq(answers)
    end
  end

  describe "form preview" do
    it "allows staff to preview deleted forms while denying other users" do
      form_post.trash!
      params = { post_id: form_post.id, form_template_data: { answers: }.to_json }
      sign_in(Fabricate(:admin))
      post("/form-templates/render.json", params:)
      expect(response.status).to eq(200)
      expect(response.parsed_body["raw"]).to eq(submission.render)

      sign_in(Fabricate(:user))
      post("/form-templates/render.json", params:)
      expect(response.status).to eq(403)

      form_post.recover!
      sign_in(Fabricate(:trust_level_4))
      post("/form-templates/render.json", params:)
      expect(response.status).to eq(403)
    end

    it "previews incomplete edits without changing saved state, even after forms are disabled" do
      original = form_post.form_data
      SiteSetting.enable_form_templates = false
      post "/form-templates/render.json",
           params: {
             post_id: form_post.id,
             form_template_data: { answers: { description: "" } }.to_json,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body["raw"]).to eq("## Invitation\n")
      expect(form_post.reload.form_data).to eq(original)
    end
  end
end
