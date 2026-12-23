# frozen_string_literal: true

describe "Composer tags with the new select controls" do
  with_select_controls(true)

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:admin)
  fab!(:category)
  fab!(:tag) { Fabricate(:tag, name: "test-tag") }

  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:toasts) { PageObjects::Components::Toasts.new }
  let(:drafts_menu) { PageObjects::Components::DraftsMenu.new }
  let(:tag_chooser) { PageObjects::Components::UiKit::DSelect.at(chooser_selector) }
  let(:legacy_tag_chooser) { PageObjects::Components::SelectKit.new(legacy_chooser_selector) }

  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
    category.set_permissions(everyone: :full)
    category.save!
  end

  def chooser_selector
    "#reply-control .tags-input .d-select-tag"
  end

  def legacy_chooser_selector
    "#reply-control .tags-input .mini-tag-chooser.select-kit"
  end

  def open_new_topic(as:, title: "Topic created with the new tag chooser")
    sign_in(as)
    visit "/new-topic"
    expect(composer).to be_opened
    composer.fill_title(title)
    composer.fill_content("This is the body of a topic with tags")
    composer.switch_category(category.name)
  end

  def have_legacy_selection(*names)
    have_css("#{legacy_chooser_selector} .formatted-selection", exact_text: names.join(", "))
  end

  def type_new_tag(name)
    tag_chooser.search(name)
    expect(tag_chooser).to have_option("tag-name:#{name}")
    tag_chooser.press(:enter)
    expect(tag_chooser).to have_chip_name(name)
  end

  def pick_create_row(name)
    tag_chooser.search(name)
    tag_chooser.select("tag-name:#{name}")
    expect(tag_chooser).to have_chip_name(name)
  end

  def save_draft_and_close
    composer.close
    expect(toasts).to have_success(I18n.t("js.composer.draft_saved"))
  end

  def resume_draft
    visit "/"
    drafts_menu.open
    drafts_menu.resume_draft
    expect(composer).to be_opened
  end

  it "requires a tag, then creates a topic with picked, typed and pasted tags" do
    category.update!(minimum_required_tags: 1)
    SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

    open_new_topic(as: user)
    composer.create

    expect(page).to have_css(
      "#reply-control .tags-input .popup-tip.bad",
      text: I18n.t("js.composer.error.tags_missing", count: 1),
    )
    expect(composer).to be_opened

    tag_chooser.select_by_name(tag.name)
    expect(tag_chooser).to have_chip_name(tag.name)
    tag_chooser.close

    type_new_tag("brand-new-tag")
    tag_chooser.close

    tag_chooser.open.paste("alpha|beta|gamma")
    expect(tag_chooser).to have_chip_name("alpha")
    expect(tag_chooser).to have_chip_name("beta")
    expect(tag_chooser).to have_chip_name("gamma")
    tag_chooser.close

    composer.create

    expect(topic_page).to have_topic_title("Topic created with the new tag chooser")
    expect(topic_page.topic_tags).to contain_exactly(
      tag.name,
      "brand-new-tag",
      "alpha",
      "beta",
      "gamma",
    )
    expect(Tag.exists?(name: "brand-new-tag")).to eq(true)
  end

  it "attaches a numeric-name tag by name in the new tag chooser when its name matches another tag's id" do
    other_tag = Fabricate(:tag, name: "other-tag")
    numeric_tag = Fabricate(:tag, name: other_tag.id.to_s)

    open_new_topic(as: user)

    tag_chooser.search(numeric_tag.name)
    tag_chooser.select(numeric_tag.id)
    expect(tag_chooser).to have_chip_name(numeric_tag.name)
    tag_chooser.close

    composer.create

    expect(topic_page).to have_topic_title("Topic created with the new tag chooser")
    expect(topic_page.topic_tags).to eq([numeric_tag.name])
    expect(Topic.last.tags).to contain_exactly(numeric_tag)
  end

  it "resumes a draft saved from the new tag chooser in the legacy chooser with all its tags" do
    other_tag = Fabricate(:tag, name: "other-tag")

    open_new_topic(as: admin)

    tag_chooser.select_by_name(tag.name)
    tag_chooser.select_by_name(other_tag.name)
    tag_chooser.close
    pick_create_row("draft-new-one")
    pick_create_row("draft-new-two")
    tag_chooser.close
    save_draft_and_close

    SiteSetting.enable_new_select_controls = false
    resume_draft

    expect(page).to have_legacy_selection(
      tag.name,
      other_tag.name,
      "draft-new-one",
      "draft-new-two",
    )

    composer.create

    expect(topic_page).to have_topic_title("Topic created with the new tag chooser")
    expect(topic_page.topic_tags).to contain_exactly(
      tag.name,
      other_tag.name,
      "draft-new-one",
      "draft-new-two",
    )
  end

  it "resumes a draft saved from the legacy chooser in the new tag chooser with all its tags" do
    other_tag = Fabricate(:tag, name: "other-tag")
    SiteSetting.enable_new_select_controls = false

    open_new_topic(as: admin)

    legacy_tag_chooser.expand
    [tag.name, other_tag.name].each do |name|
      legacy_tag_chooser.search(name)
      legacy_tag_chooser.select_row_by_name(name)
    end
    %w[draft-new-one draft-new-two].each do |name|
      legacy_tag_chooser.search(name)
      legacy_tag_chooser.select_row_by_value(name)
    end
    legacy_tag_chooser.collapse
    save_draft_and_close

    SiteSetting.enable_new_select_controls = true
    resume_draft

    expect(tag_chooser).to have_chip_name(tag.name)
    expect(tag_chooser).to have_chip_name(other_tag.name)
    expect(tag_chooser).to have_chip_name("draft-new-one")
    expect(tag_chooser).to have_chip_name("draft-new-two")

    composer.create

    expect(topic_page).to have_topic_title("Topic created with the new tag chooser")
    expect(topic_page.topic_tags).to contain_exactly(
      tag.name,
      other_tag.name,
      "draft-new-one",
      "draft-new-two",
    )
  end

  it "refetches the new tag chooser's options when the category changes while it is closed" do
    tag_a = Fabricate(:tag, name: "only-in-a")
    tag_b = Fabricate(:tag, name: "only-in-b")
    category_a = Fabricate(:category, name: "Category A")
    category_b = Fabricate(:category, name: "Category B")
    category_a.update!(allowed_tags: [tag_a.name])
    category_b.update!(allowed_tags: [tag_b.name])

    sign_in(user)
    visit "/new-topic"
    expect(composer).to be_opened

    composer.switch_category(category_a.name)
    tag_chooser.open
    expect(tag_chooser).to have_option_name(tag_a.name)
    expect(tag_chooser).to have_no_option_name(tag_b.name)
    tag_chooser.close

    composer.switch_category(category_b.name)
    tag_chooser.open
    expect(tag_chooser).to have_option_name(tag_b.name)
    expect(tag_chooser).to have_no_option_name(tag_a.name)
  end

  it "saves the original tags in a draft" do
    tag_one = Fabricate(:tag, name: "tag-one")
    tag_two = Fabricate(:tag, name: "tag-two")
    topic = Fabricate(:topic, user: admin, tags: [tag_one, tag_two])
    Fabricate(:post, topic: topic, user: admin)

    sign_in(admin)
    visit topic.url

    find("#post_1 .post-controls .edit").click
    expect(composer).to be_opened

    expect(tag_chooser).to have_chip_name("tag-one")

    composer.fill_content("Updated content for draft test")

    draft = nil
    try_until_success(reason: "saving a draft") do
      draft = Draft.find_by(user: admin)
      expect(draft).to be_present
    end

    original_tag_ids = JSON.parse(draft.data)["original_tags"].map { |t| t["id"] }
    expect(original_tag_ids).to contain_exactly(tag_one.id, tag_two.id)
  end

  it "adds a tag from the title editor, and disables a one-per-topic sibling when editing" do
    other_tag = Fabricate(:tag, name: "other-tag")
    todo_tag = Fabricate(:tag, name: "todo")
    ready_tag = Fabricate(:tag, name: "ready-to-deploy")
    Fabricate(:tag_group, name: "Workflow", tags: [todo_tag, ready_tag], one_per_topic: true)
    topic = Fabricate(:topic, user: admin, tags: [todo_tag])
    post = Fabricate(:post, topic:, user: admin)
    edit_tag_chooser = PageObjects::Components::UiKit::DSelect.at("#topic-title .d-select-tag")

    sign_in(admin)
    topic_page.visit_topic(topic)
    topic_page.click_topic_edit_title

    edit_tag_chooser.select_by_name(other_tag.name)
    expect(edit_tag_chooser).to have_chip_name(other_tag.name)
    edit_tag_chooser.close
    topic_page.click_topic_title_submit_edit

    expect(page).to have_no_css("#topic-title .submit-edit")
    expect(topic_page.topic_tags).to contain_exactly(todo_tag.name, other_tag.name)
    expect(topic.reload.tags).to contain_exactly(todo_tag, other_tag)

    topic_page.click_post_action_button(post, :edit)
    expect(composer).to be_opened

    tag_chooser.search(ready_tag.name)

    expect(tag_chooser).to have_disabled_option(ready_tag.id)
  end
end
