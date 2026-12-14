# frozen_string_literal: true

RSpec.describe "Editable form submissions" do
  fab!(:user, :admin)
  fab!(:form_template) { Fabricate(:form_template, template: <<~YAML) }
        - id: description
          type: input
          attributes:
            label: Description
          validations:
            required: true
        - id: seats
          type: input
          attributes:
            label: Seats
          validations:
            type: number
        - id: confirmed
          type: checkbox
          attributes:
            label: Confirmed
        - id: options
          type: multi-select
          attributes:
            label: Options
          choices: [1, 2, 3]
      YAML
  fab!(:category) { Fabricate(:category, form_template_ids: [form_template.id]) }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:drafts_page) { PageObjects::Pages::UserActivityDrafts.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  before do
    SiteSetting.enable_form_templates = true
    SiteSetting.show_preview_for_form_templates = false
    sign_in(user)
  end

  it "restores an incomplete form draft after closing and reloading without preview" do
    visit "/new-topic?category_id=#{category.id}"
    expect(page).to have_css("#form-template-form")
    find("input[name='seats']").fill_in(with: "0")
    find("select[name='options']").select("1")
    find("select[name='options']").select("3")
    composer.discard
    discard_modal = PageObjects::Modals::DiscardDraft.new
    expect(discard_modal).to be_open
    discard_modal.click_cancel
    composer.close
    expect(composer).to be_closed

    drafts_page.visit(user)
    expect(drafts_page).to have_drafts(count: 1)
    find(".post-list-item .resume-draft").click
    expect(page).to have_field("seats", with: "0")
    expect(page).to have_select("options", selected: %w[1 3])
    expect(page).to have_unchecked_field("confirmed")
    expect(page).to have_field("description", with: "")
  end

  it "recovers only the rendered text when a category replaces its form" do
    form_template.update!(output_template: "Details: {{ answers.description }}")
    visit "/new-topic?category_id=#{category.id}"
    find("input[name='description']").fill_in(with: "A saved draft")
    find("input[name='seats']").fill_in(with: "12345")
    composer.close
    expect(composer).to be_closed
    replacement = Fabricate(:form_template, template: "- id: replacement\n  type: input")
    category.update!(form_template_ids: [replacement.id])
    other_category = Fabricate(:category, form_template_ids: [replacement.id])
    drafts_page.visit(user)
    find(".post-list-item .resume-draft").click
    expect(page).to have_css("textarea.d-editor-input")
    expect(find("textarea.d-editor-input").value).to eq("Details: A saved draft")

    composer.switch_category(other_category.name)
    expect(page).to have_field("replacement")
  end

  it "keeps edited Markdown when forms are enabled again" do
    visit "/new-topic?category_id=#{category.id}"
    find("input[name='description']").fill_in(with: "A saved draft")
    composer.close
    expect(composer).to be_closed

    SiteSetting.enable_form_templates = false
    drafts_page.visit(user)
    find(".post-list-item .resume-draft").click
    composer.fill_content("My new Markdown after recovering the draft")
    composer.close
    expect(composer).to be_closed

    SiteSetting.enable_form_templates = true
    drafts_page.visit(user)
    find(".post-list-item .resume-draft").click
    composer.fill_title("A title for the recovered draft")
    expect(page).to have_no_css("#form-template-form")
    expect(composer).to have_content("My new Markdown after recovering the draft")
    composer.create
    expect(topic_page).to have_post_content(
      post_number: 1,
      content: "My new Markdown after recovering the draft",
    )
  end

  it "publishes with an empty tag group and an optional multiple chooser" do
    SiteSetting.tagging_enabled = true
    group = Fabricate(:tag_group, tags: [Fabricate(:tag)])
    form_template.update!(template: <<~YAML)
      - id: description
        type: input
      - id: genre
        type: tag-chooser
        tag_group: "#{group.name}"
        attributes:
          multiple: true
          none_label: None
    YAML
    group.tags.clear
    visit "/new-topic?category_id=#{category.id}"
    composer.fill_title("An invitation without a genre")
    find("input[name='description']").fill_in(
      with: "An invitation with a sufficiently long description.",
    )
    expect(page).to have_select("genre", selected: "None")
    composer.create
    expect(topic_page).to have_topic_title("An invitation without a genre")
  end

  it "reopens and edits a published form using its saved definition" do
    submission =
      FormTemplate::Submission.from_template(
        form_template,
        answers: {
          "description" => "An original sufficiently long description.",
          "seats" => "0",
          "confirmed" => false,
          "options" => %w[1 3],
        },
      )
    form_post =
      Fabricate(:post, user:, post_number: 1, raw: submission.render, form_data: submission.to_h)
    form_template.destroy!
    topic_page.visit_topic(form_post.topic)
    topic_page.click_post_action_button(form_post, :edit)
    expect(page).to have_field("description", with: submission.answers["description"])
    expect(page).to have_select("options", selected: %w[1 3])
    composer.discard
    expect(composer).to be_closed
    expect(PageObjects::Modals::DiscardDraft.new).to be_closed
    topic_page.click_post_action_button(form_post, :edit)
    composer.fill_title("An updated topic title")
    find("input[name='description']").fill_in(with: "An updated sufficiently long description.")
    composer.submit
    expect(composer).to be_closed
    expect(topic_page).to have_topic_title("An updated topic title")
    expect(topic_page).to have_post_content(
      post_number: 1,
      content: "An updated sufficiently long description.",
    )
    topic_page.click_post_action_button(form_post, :edit)
    expect(page).to have_field("description", with: "An updated sufficiently long description.")
  end

  it "restores a large edit draft and detects a concurrent change to an omitted answer" do
    SiteSetting.max_post_length = 90_000
    SiteSetting.tagging_enabled = true
    tag = Fabricate(:tag, name: "strategy")
    fields = YAML.safe_load(form_template.template)
    fields << { "id" => "notes", "type" => "textarea" }
    fields << {
      "id" => "genre",
      "type" => "tag-chooser",
      "attributes" => {
        "multiple" => true,
      },
      "choices" => [{ "id" => tag.id, "name" => tag.name }],
    }
    form_template.update!(template: fields.to_yaml, output_template: "{{ answers.description }}")
    answers = { "description" => "A long answer. " * 5_900, "notes" => "private notes " * 4_450 }
    submission = FormTemplate::Submission.from_template(form_template, answers:)
    form_post =
      Fabricate(
        :post,
        user:,
        post_number: 1,
        raw: submission.normalized_raw,
        form_data: submission.to_h,
      )

    topic_page.visit_topic(form_post.topic)
    topic_page.click_post_action_button(form_post, :edit)
    find("input[name='seats']").fill_in(with: "12")
    composer.close
    expect(composer).to be_closed

    concurrent = submission.with_answers(answers.merge("notes" => "Updated elsewhere"))
    PostRevisor.new(form_post).revise!(
      Fabricate(:admin),
      { form_data: concurrent.to_h },
      force_new_version: true,
    )
    drafts_page.visit(user)
    expect(drafts_page).to have_drafts(count: 1)
    find(".post-list-item .resume-draft").click
    expect(page).to have_field("seats", with: "12")
    expect(page).to have_field("notes", with: answers["notes"])
    expect(page).to have_field("description", with: answers["description"])
    original_title = form_post.topic.title
    composer.fill_title("A new title that must not be published")
    select "STRATEGY", from: "genre"
    composer.submit
    expect(page).to have_text(I18n.t("edit_conflict"))
    expect(form_post.reload.form_data.fetch("answers")).to eq(concurrent.answers)
    expect(form_post.topic.reload.title).to eq(original_title)
    expect(form_post.topic.tags).to be_empty
    expect(Draft.where(user: user, draft_key: form_post.topic.draft_key)).to exist
  end

  it "does not overwrite a concurrent topic edit when resuming a form draft" do
    SiteSetting.tagging_enabled = true
    tag = Fabricate(:tag)
    submission =
      FormTemplate::Submission.from_template(
        form_template,
        answers: {
          "description" => "A sufficiently long description.",
        },
      )
    form_post =
      Fabricate(:post, user:, post_number: 1, raw: submission.render, form_data: submission.to_h)
    topic = form_post.topic
    topic_page.visit_topic(topic)
    topic_page.click_post_action_button(form_post, :edit)
    find("input[name='seats']").fill_in(with: "12")
    composer.close
    expect(composer).to be_closed

    PostRevisor.new(form_post).revise!(
      Fabricate(:admin),
      { title: "A title changed by another editor", tags: [tag.name] },
      force_new_version: true,
    )
    expect(topic.reload.tags).to contain_exactly(tag)
    drafts_page.visit(user)
    find(".post-list-item .resume-draft").click
    expect(page).to have_field("seats", with: "12")
    composer.submit
    expect(page).to have_text(I18n.t("edit_conflict"))
    expect(topic.reload.title).to eq("A title changed by another editor")
    expect(topic.tags).to contain_exactly(tag)
  end

  it "moves the topic with its replacement tags in the form revision" do
    SiteSetting.tagging_enabled = true
    old_tag = Fabricate(:tag)
    new_tag = Fabricate(:tag)
    destination = Fabricate(:category)
    destination.allowed_tags = [new_tag.name]
    destination.save!
    author = Fabricate(:trust_level_3)
    sign_in(author)
    submission =
      FormTemplate::Submission.from_template(
        form_template,
        answers: {
          "description" => "A sufficiently long description.",
        },
      )
    topic = Fabricate(:topic, user: author, category:, tags: [old_tag])
    form_post =
      Fabricate(
        :post,
        topic:,
        user: author,
        post_number: 1,
        raw: submission.render,
        form_data: submission.to_h,
      )
    topic_page.visit_topic(topic)
    topic_page.click_post_action_button(form_post, :edit)
    find("input[name='seats']").fill_in(with: "12")
    chooser = PageObjects::Components::SelectKit.new(".mini-tag-chooser")
    chooser.unselect_by_name(old_tag.name)
    composer.switch_category(destination.name)
    chooser.expand
    chooser.select_row_by_name(new_tag.name)
    chooser.collapse
    composer.submit
    expect(composer).to be_closed
    page.refresh
    expect(page).to have_css(".title-wrapper .topic-category", text: destination.name)
    expect(topic_page).to have_topic_tag(new_tag.name)
    expect(topic_page).to have_post_content(post_number: 1, content: "12")
  end

  it "saves the chooser and its topic tag together" do
    SiteSetting.tagging_enabled = true
    tag = Fabricate(:tag, name: "strategy")
    fields = YAML.safe_load(form_template.template)
    fields << {
      "id" => "genre",
      "type" => "tag-chooser",
      "attributes" => {
        "multiple" => true,
      },
      "choices" => [{ "id" => tag.id, "name" => tag.name }],
    }
    form_template.update!(template: fields.to_yaml, output_template: "{{ answers.description }}")
    submission =
      FormTemplate::Submission.from_template(
        form_template,
        answers: {
          "description" => "A sufficiently long description.",
        },
      )
    form_post =
      Fabricate(:post, user:, post_number: 1, raw: submission.render, form_data: submission.to_h)
    topic_page.visit_topic(form_post.topic)
    topic_page.click_post_action_button(form_post, :edit)
    select "STRATEGY", from: "genre"
    composer.submit
    expect(composer).to be_closed
    expect(form_post.reload.form_submission.answers["genre"]).to eq(["STRATEGY"])
    expect(form_post.topic.tags).to contain_exactly(tag)
  end

  it "keeps a required answer when its selected tag has disappeared" do
    fields = YAML.safe_load(form_template.template)
    tag = Fabricate(:tag, name: "original")
    other = Fabricate(:tag, name: "alternate")
    fields << {
      "id" => "single",
      "type" => "tag-chooser",
      "attributes" => {
        "multiple" => false,
        "none_label" => "No game",
      },
      "choices" => [tag, other].map { |choice| { "id" => choice.id, "name" => choice.name } },
    }
    fields << {
      "id" => "optional",
      "type" => "tag-chooser",
      "attributes" => {
        "multiple" => true,
      },
      "choices" => [tag, other].map { |choice| { "id" => choice.id, "name" => choice.name } },
    }
    fields << {
      "id" => "game",
      "type" => "tag-chooser",
      "attributes" => {
        "multiple" => true,
      },
      "validations" => {
        "required" => true,
      },
      "choices" => [tag, other].map { |choice| { "id" => choice.id, "name" => choice.name } },
    }
    form_template.update!(template: fields.to_yaml)
    answers = {
      "description" => "A sufficiently long description.",
      "game" => [tag.name],
      "optional" => [tag.name],
      "single" => tag.name,
    }
    submission = FormTemplate::Submission.from_template(form_template, answers:)
    form_post =
      Fabricate(:post, user:, post_number: 1, raw: submission.render, form_data: submission.to_h)
    topic_page.visit_topic(form_post.topic)
    topic_page.click_post_action_button(form_post, :edit)
    expect(page).to have_select("game", selected: ["ORIGINAL"])
    composer.close
    expect(composer).to be_closed

    tag.destroy!
    page.refresh
    topic_page.click_post_action_button(form_post, :edit)
    expect(page).to have_select("game", options: ["ALTERNATE"])
    expect(page).to have_select("single", selected: "Saved tag unavailable")
    select "No game", from: "single"
    select "ALTERNATE", from: "optional"
    unselect "ALTERNATE", from: "optional"
    find("input[name='description']").fill_in(with: "An updated description.")
    composer.submit
    expect(composer).to be_closed
    expect(form_post.reload.form_submission.answers).to eq(
      answers.except("optional").merge("description" => "An updated description.", "single" => ""),
    )
  end

  it "preserves absent and null answers while removing a saved upload" do
    fields = YAML.safe_load(form_template.template)
    fields << { "id" => "files", "type" => "upload", "attributes" => { "allow_multiple" => true } }
    fields << { "id" => "notes", "type" => "input" }
    fields << {
      "id" => "game",
      "type" => "tag-chooser",
      "attributes" => {
        "multiple" => true,
      },
      "choices" => [],
    }
    form_template.update!(template: fields.to_yaml)
    first_file = "[first.pdf|attachment](https://example.com/first.pdf) (1 KB)"
    second_file = "[second.pdf|attachment](https://example.com/second.pdf) (2 KB)"
    answers = {
      "description" => "An original sufficiently long description.",
      "confirmed" => nil,
      "notes" => nil,
      "options" => [],
      "files" => "#{first_file}\n#{second_file}",
    }
    submission = FormTemplate::Submission.from_template(form_template, answers:)
    form_post =
      Fabricate(:post, user:, post_number: 1, raw: submission.render, form_data: submission.to_h)
    topic_page.visit_topic(form_post.topic)
    topic_page.click_post_action_button(form_post, :edit)
    first(".form-template-field__remove-upload").click
    expect(page).to have_css(".form-template-field__uploaded-files li", count: 1)
    composer.submit
    expect(composer).to be_closed
    expect(form_post.reload.form_data["answers"]).to eq(answers.merge("files" => second_file))
    expect(form_post.raw).not_to include(first_file)
  end
end
