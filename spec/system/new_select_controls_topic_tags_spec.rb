# frozen_string_literal: true

describe "Topic and PM tags with the new select controls" do
  with_select_controls(true)

  fab!(:user_tl1) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:user_tl2) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:user_tl3) { Fabricate(:user, trust_level: TrustLevel[3]) }

  fab!(:admin)

  fab!(:tag_one) { Fabricate(:tag, name: "tag-one") }
  fab!(:tag_two) { Fabricate(:tag, name: "tag-two") }
  fab!(:tag_three) { Fabricate(:tag, name: "tag-three") }

  fab!(:category)

  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
    SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_1]
    SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:trust_level_2]
    SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_3]
  end

  let(:discovery) { PageObjects::Pages::Discovery.new }
  let(:category_page) { PageObjects::Pages::Category.new }
  let(:tag_page) { PageObjects::Pages::Tag.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:composer_tag_chooser) do
    PageObjects::Components::UiKit::DSelect.at(".tags-input .d-select-tag")
  end
  let(:title_tag_chooser) do
    PageObjects::Components::UiKit::DSelect.at(".edit-tags__wrapper .d-select-tag")
  end

  def pick_tags(chooser, *names)
    chooser.open
    names.each do |name|
      chooser.search(name)
      chooser.select_by_name(name)
    end
    chooser.close
  end

  it "creates and edits topic tags with the new select controls" do
    sign_in(user_tl1)

    visit "/new-topic"
    expect(composer).to be_opened

    composer.fill_title("Topic with tags test")
    composer.fill_content("This is a test topic with tags")
    pick_tags(composer_tag_chooser, "tag-one", "tag-two")

    composer.submit

    expect(topic_page).to have_topic_title("Topic with tags test")
    expect(topic_page.topic_tags).to include("tag-one", "tag-two")

    topic_page.click_topic_edit_title
    expect(topic_page).to have_topic_title_editor

    title_tag_chooser.remove_by_name("tag-two")
    pick_tags(title_tag_chooser, "tag-three")
    topic_page.click_topic_title_submit_edit

    expect(topic_page).to have_no_topic_title_editor
    expect(topic_page.topic_tags).to include("tag-one", "tag-three")
    expect(topic_page.topic_tags).not_to include("tag-two")

    # TL1 users can't create tags
    topic_page.click_topic_edit_title
    expect(topic_page).to have_topic_title_editor

    title_tag_chooser.open
    title_tag_chooser.search("tag-four")
    expect(title_tag_chooser).to have_no_option("tag-name:tag-four")
    expect(title_tag_chooser).to have_no_option_name("tag-four")
    title_tag_chooser.close

    topic_url = page.current_url
    sign_in(user_tl3)
    visit(topic_url)

    topic_page.click_topic_edit_title
    expect(topic_page).to have_topic_title_editor

    title_tag_chooser.open
    title_tag_chooser.search("tag-four")
    title_tag_chooser.select("tag-name:tag-four")
    title_tag_chooser.close

    topic_page.click_topic_title_submit_edit

    expect(topic_page).to have_no_topic_title_editor
    expect(topic_page.topic_tags).to include("tag-four")
    expect(Tag.exists?(name: "tag-four")).to eq(true)
  end

  it "creates and edits PM tags with the new select controls" do
    sign_in(user_tl1)

    visit "/new-message"
    expect(composer).to be_opened
    expect(page).to have_no_css(".tags-input .d-select-tag")

    sign_in(user_tl2)

    visit "/new-message"
    expect(composer).to be_opened

    composer.fill_title("PM with tags test")
    composer.fill_content("This is a test PM with tags")
    composer.select_pm_user(user_tl1.username)
    composer.select_pm_user(user_tl3.username)
    pick_tags(composer_tag_chooser, "tag-one", "tag-two")

    composer.submit

    expect(page).to have_css("#topic-title")
    expect(topic_page.topic_tags).to include("tag-one", "tag-two")

    topic_page.click_topic_edit_title
    expect(topic_page).to have_topic_title_editor

    title_tag_chooser.remove_by_name("tag-two")
    pick_tags(title_tag_chooser, "tag-three")

    topic_page.click_topic_title_submit_edit

    expect(topic_page).to have_no_topic_title_editor
    expect(topic_page.topic_tags).to include("tag-one", "tag-three")
    expect(topic_page.topic_tags).not_to include("tag-two")
  end

  it "offers child tags of a selected parent tag in the new select controls" do
    parent_tag = Fabricate(:tag, name: "cap")
    child_tags = %w[cap-approved cap-closed cap-open].map { |name| Fabricate(:tag, name:) }

    Fabricate(
      :tag_group,
      name: "Corrective Action Plans",
      parent_tag: parent_tag,
      one_per_topic: true,
      tags: child_tags,
    )

    topic = Fabricate(:topic, user: admin, tags: [parent_tag])
    Fabricate(:post, topic: topic, user: admin)

    sign_in(admin)
    visit topic.url

    topic_page.click_topic_edit_title
    expect(topic_page).to have_topic_title_editor

    title_tag_chooser.open
    title_tag_chooser.search("cap-")

    expect(title_tag_chooser).to have_option_name("cap-approved")
    expect(title_tag_chooser).to have_option_name("cap-closed")
    expect(title_tag_chooser).to have_option_name("cap-open")

    title_tag_chooser.close
    topic_page.click_topic_title_cancel_edit

    find("#post_1 .post-controls .edit").click
    expect(composer).to be_opened

    expect(composer_tag_chooser).to have_chip_name("cap")

    composer_tag_chooser.open
    composer_tag_chooser.search("cap-")

    expect(composer_tag_chooser).to have_option_name("cap-approved")
    expect(composer_tag_chooser).to have_option_name("cap-closed")
    expect(composer_tag_chooser).to have_option_name("cap-open")
  end
end
