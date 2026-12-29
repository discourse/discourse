# frozen_string_literal: true

RSpec.describe "Suggested Edits" do
  fab!(:category)
  fab!(:suggest_group, :group)
  fab!(:review_group, :group)
  fab!(:suggester) { Fabricate(:user, groups: [suggest_group]) }
  fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }
  fab!(:topic_author) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:first_post) do
    create_post(user: topic_author, category: category, raw: "Original post content here.")
  end
  fab!(:reply) { create_post(topic: first_post.topic, raw: "This is a reply.") }

  let(:suggested_edits_page) { PageObjects::Pages::SuggestedEdits.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:toasts) { PageObjects::Components::Toasts.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.suggested_edits_suggest_groups = suggest_group.id.to_s
    SiteSetting.suggested_edits_review_groups = review_group.id.to_s
    SiteSetting.suggested_edits_included_categories = category.id.to_s
  end

  it "lets a suggester create, revise, withdraw and restart a suggestion" do
    sign_in(suggester)
    topic_page.visit_topic(first_post.topic)
    expect(suggested_edits_page).to have_suggest_edit_button(first_post)
    expect(suggested_edits_page).to have_no_suggest_edit_button(reply)

    suggested_edits_page.click_suggest_edit(first_post)
    composer.fill_content("First suggested change.")
    composer.create

    expect(composer).to be_closed
    expect(toasts).to have_success(I18n.t("js.discourse_suggested_edits.toast.created"))
    expect(suggested_edits_page).to have_own_banner

    suggested_edits_page.click_own_banner_edit
    expect(composer).to have_value("First suggested change.")
    composer.fill_content("Revised suggested change.")
    composer.create

    expect(composer).to be_closed

    suggested_edits_page.click_suggest_edit(first_post)
    expect(composer).to have_value("Revised suggested change.")
    composer.close
    expect(composer).to be_closed

    suggested_edits_page.click_own_banner_withdraw
    dialog.click_yes
    expect(suggested_edits_page).to have_no_own_banner

    suggested_edits_page.click_suggest_edit(first_post)
    expect(composer).to have_value("Original post content here.")
  end

  it "lets a reviewer dismiss one suggestion and decide each change of another" do
    raw = "Greetings all.\n\nThis stays.\n\n- red\n- green\n- blue\n\nThat is all."
    first_post.revise(topic_author, { raw: }, force_new_version: true)
    [
      raw.sub("Greetings", "Unwanted"),
      raw.sub("Greetings", "Welcome").sub("red", "crimson").sub("blue", "navy"),
    ].each do |raw_suggestion|
      Fabricate(
        :suggested_edit_with_changes,
        post: first_post,
        raw_suggestion:,
        base_post_version: first_post.version,
      )
    end

    sign_in(reviewer)
    topic_page.visit_topic(first_post.topic)
    suggested_edits_page.click_review
    expect(suggested_edits_page).to have_full_post(text: "Unwanted")

    suggested_edits_page.dismiss_suggestion
    dialog.click_danger
    expect(suggested_edits_page).to have_selected_change("Changed: Welcome all.")

    suggested_edits_page.select_view_mode("side-by-side")
    expect(suggested_edits_page).to have_rendered_preview(
      mode: "side-by-side",
      text: "Welcome all.",
    )
    suggested_edits_page.select_view_mode("source")
    expect(suggested_edits_page).to have_source_diff(text: "Welcome")
    suggested_edits_page.select_view_mode("full-post")

    suggested_edits_page.accept_selected_change
    expect(suggested_edits_page).to have_selected_change("Changed: crimson")
    suggested_edits_page.reject_selected_change
    expect(suggested_edits_page).to have_selected_change("Changed: navy")
    suggested_edits_page.accept_selected_change
    expect(suggested_edits_page).to have_review_complete
    expect(suggested_edits_page).to have_no_full_post(text: "Greetings")

    suggested_edits_page.apply_accepted

    expect(suggested_edits_page).to have_no_review_modal
    expect(suggested_edits_page).to have_no_review_banner
    expect(topic_page).to have_post_content(
      post_number: first_post.post_number,
      content: "Welcome all.",
    )
    expect(first_post.reload.raw).to eq(
      "Welcome all.\n\nThis stays.\n\n- red\n- green\n- navy\n\nThat is all.",
    )
  end

  it "only suggests what was edited in the rich editor and marks it" do
    raw = "## Intro\nA __bold__ start.\n\n- one\n- two\n\n\nThe end."
    first_post.revise(topic_author, { raw: }, force_new_version: true)
    suggester.user_option.update!(composition_mode: UserOption.composition_mode_types[:rich])

    sign_in(suggester)
    topic_page.visit_topic(first_post.topic)
    suggested_edits_page.click_suggest_edit(first_post)
    expect(composer).to have_rich_editor_active
    expect(suggested_edits_page).to have_no_changed_block_markers

    composer.rich_editor.find("p", text: "The end.").click
    page.send_keys(:end, " Really.")
    expect(suggested_edits_page).to have_changed_block_markers(count: 1)
    expect(suggested_edits_page).to have_changed_text_markers
    composer.create

    expect(composer).to be_closed
    expect(SuggestedEdit.sole.edit_changes.sole).to have_attributes(
      before_text: "The end.",
      after_text: "The end. Really.",
    )
  end
end
