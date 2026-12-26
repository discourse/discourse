# frozen_string_literal: true

describe "Tags" do
  with_select_controls(false)

  fab!(:user_tl1) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:user_tl2) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:user_tl3) { Fabricate(:user, trust_level: TrustLevel[3]) }

  fab!(:admin)

  fab!(:tag_one) { Fabricate(:tag, name: "tag-one") }
  fab!(:tag_two) { Fabricate(:tag, name: "tag-two") }
  fab!(:tag_three) { Fabricate(:tag, name: "tag-three") }

  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
    SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_1]
    SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:trust_level_2]
    SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_3]
  end

  describe "create/edit topics and PMs with tags" do
    let(:topic_page) { PageObjects::Pages::Topic.new }
    let(:composer) { PageObjects::Components::Composer.new }
    let(:mini_tag_chooser) { PageObjects::Components::SelectKit.new(".mini-tag-chooser") }

    it "creates and edits topic / PM tags" do
      sign_in(user_tl1)

      ## Topic ----

      # topic - creation with two tags
      visit "/new-topic"
      expect(composer).to be_opened

      composer.fill_title("Topic with tags test")
      composer.fill_content("This is a test topic with tags")

      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-one")
      mini_tag_chooser.select_row_by_name("tag-one")
      mini_tag_chooser.search("tag-two")
      mini_tag_chooser.select_row_by_name("tag-two")
      mini_tag_chooser.collapse

      composer.submit

      # topic - tags shown in topic view
      expect(topic_page).to have_topic_title("Topic with tags test")
      expect(topic_page.topic_tags).to include("tag-one", "tag-two")

      # topic - add one and remove one tag
      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.unselect_by_name("tag-two")
      mini_tag_chooser.select_row_by_name("tag-three")
      topic_page.click_topic_title_submit_edit

      expect(topic_page.topic_tags).to include("tag-one", "tag-three")
      expect(topic_page.topic_tags).not_to include("tag-two")

      # topic - tag creation fails for TL1 user
      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-four")
      expect(mini_tag_chooser).to have_no_option_name("tag-four")
      mini_tag_chooser.collapse_with_escape

      # topic - tag creation for TL3 user
      topic_url = page.current_url
      sign_in(user_tl3)
      visit(topic_url)

      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-four")
      mini_tag_chooser.select_row_by_name("tag-four")
      mini_tag_chooser.collapse_with_escape

      topic_page.click_topic_title_submit_edit

      expect(topic_page.topic_tags).to include("tag-four")

      ## PM ----

      # PM - creation with tags fails for TL1 user
      sign_in(user_tl1)

      visit "/new-message"
      expect(composer).to be_opened
      expect(mini_tag_chooser).to be_hidden

      # PM - creation with tags for TL2 user
      sign_in(user_tl2)

      visit "/new-message"
      expect(composer).to be_opened

      composer.fill_title("PM with tags test")
      composer.fill_content("This is a test PM with tags")
      composer.select_pm_user(user_tl1.username)
      composer.select_pm_user(user_tl3.username)
      mini_tag_chooser.expand
      mini_tag_chooser.search("tag-one")
      mini_tag_chooser.select_row_by_name("tag-one")
      mini_tag_chooser.search("tag-two")
      mini_tag_chooser.select_row_by_name("tag-two")
      mini_tag_chooser.collapse_with_escape

      composer.submit

      # PM - tags shown in topic_view
      expect(page).to have_css("#topic-title")
      expect(topic_page.topic_tags).to include("tag-one", "tag-two")

      # PM - remove one and add one tag
      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.unselect_by_name("tag-two")
      mini_tag_chooser.select_row_by_name("tag-three")
      mini_tag_chooser.collapse_with_escape

      topic_page.click_topic_title_submit_edit

      # PM - tag updated in topic view
      expect(topic_page.topic_tags).to include("tag-one", "tag-three")
      expect(topic_page.topic_tags).not_to include("tag-two")
    end

    it "saves draft correctly when editing topic with tags" do
      topic = Fabricate(:topic, user: admin, tags: [tag_one, tag_two])
      Fabricate(:post, topic: topic, user: admin)

      sign_in(admin)
      visit topic.url

      find("#post_1 .post-controls .edit").click
      expect(composer).to be_opened

      # wait for composer to load topic data including tags
      # this ensures originalTags is set from topic.tags
      expect(page).to have_css(".mini-tag-chooser", text: "tag-one")

      page.execute_script("globalThis.__discourseSystemTestFastDraftAutosave = true")
      composer.fill_content("Updated content for draft test")

      draft = nil
      try_until_success(reason: "saving a draft") do
        draft = Draft.find_by(user: admin)
        expect(draft).to be_present
      end

      # check that original_tags is in the draft data as tag objects
      draft_data = JSON.parse(draft.data)
      original_tag_ids = draft_data["original_tags"].map { |t| t["id"] }
      expect(original_tag_ids).to contain_exactly(tag_one.id, tag_two.id)
    end

    it "shows child tags when parent tag is selected in topic title editor and composer" do
      parent_tag = Fabricate(:tag, name: "cap")
      child_tag_approved = Fabricate(:tag, name: "cap-approved")
      child_tag_closed = Fabricate(:tag, name: "cap-closed")
      child_tag_open = Fabricate(:tag, name: "cap-open")

      tag_group =
        Fabricate(
          :tag_group,
          name: "Corrective Action Plans",
          parent_tag: parent_tag,
          one_per_topic: true,
          tags: [child_tag_approved, child_tag_closed, child_tag_open],
        )

      topic = Fabricate(:topic, user: admin, tags: [parent_tag])
      Fabricate(:post, topic: topic, user: admin)

      sign_in(admin)
      visit topic.url

      topic_page.click_topic_edit_title
      expect(topic_page).to have_topic_title_editor

      mini_tag_chooser.expand
      mini_tag_chooser.search("cap-")

      expect(mini_tag_chooser).to have_option_name("cap-approved")
      expect(mini_tag_chooser).to have_option_name("cap-closed")
      expect(mini_tag_chooser).to have_option_name("cap-open")

      mini_tag_chooser.collapse_with_escape
      topic_page.click_topic_title_cancel_edit

      find("#post_1 .post-controls .edit").click
      expect(composer).to be_opened

      expect(page).to have_css(".mini-tag-chooser", text: "cap")

      composer_tag_chooser =
        PageObjects::Components::SelectKit.new(".composer-fields .mini-tag-chooser")
      composer_tag_chooser.expand
      composer_tag_chooser.search("cap-")

      expect(composer_tag_chooser).to have_option_name("cap-approved")
      expect(composer_tag_chooser).to have_option_name("cap-closed")
      expect(composer_tag_chooser).to have_option_name("cap-open")
    end
  end
end
