# frozen_string_literal: true

describe "Classifying reviewable moderation" do
  fab!(:admin)
  fab!(:topic, :topic_with_op)

  let(:review_page) { PageObjects::Pages::Review.new }
  let(:modal) { PageObjects::Modals::DsaModeration.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:rule) { { ground: "Be respectful", explanation: "Personal attacks are not allowed." } }
  let(:category) { I18n.t("dsa_statements.categories.STATEMENT_CATEGORY_OTHER_VIOLATION_TC") }
  let(:changed_category) { I18n.t("dsa_statements.categories.STATEMENT_CATEGORY_SCAMS_AND_FRAUD") }
  let(:dsa_help) { I18n.t("js.dsa_statements.help").split("<br>").first }
  let(:context_question) do
    review_page.flagged_context_question("reviewable_flagged_post", "inappropriate")
  end

  let(:note) do
    I18n.t("dsa_statements.classification_note", ground: rule[:ground], category:).gsub("\n", " ")
  end

  before do
    enable_dsa_reporting(community_rules: [rule])
    sign_in(admin)
  end

  it "preserves suspension details and classification when navigating back, and leaves the review pending if cancelled" do
    SiteSetting.reviewable_claiming = "disabled"
    post = Fabricate(:post, topic: topic)
    flagger = Fabricate(:user, trust_level: TrustLevel[3])
    reviewable = PostActionCreator.create(flagger, post, :inappropriate).reviewable
    Fabricate(:dsa_statement_of_record, reviewable_id: reviewable.id)
    penalty_modal = PageObjects::Modals::PenalizeUser.new("suspend")

    review_page.visit_reviewable(reviewable)

    expect(review_page).to have_context_question(reviewable, context_question)
    expect(review_page).to have_no_standalone_classification

    review_page.select_bundled_action(reviewable, "post-agree_and_suspend", bundle_index: 1)

    expect(modal).to have_action_title(I18n.t("admin_js.admin.user.suspend_modal_title"))
    expect(modal).to have_cancel_button
    expect(review_page).to have_context_question(reviewable, context_question)

    penalty_modal.set_future_date("two_weeks")

    expect(modal).to have_disabled_continue

    penalty_modal.fill_in_suspend_reason("Repeated personal attacks.")
    modal.continue

    expect(modal).to have_action_title(I18n.t("admin_js.admin.user.suspend_modal_title"))
    expect(modal).to have_classification
    expect(modal).to have_selected_rule(rule[:ground])
    expect(modal).to have_focused_step(I18n.t("js.dsa_statements.title"))
    expect(modal).to have_no_cancel_button

    modal.open_dsa_help

    expect(modal).to have_classification_help(dsa_help)
    expect(modal).to have_dsa_learn_more_link(
      "https://digital-strategy.ec.europa.eu/en/policies/dsa-impact-platforms",
    )

    expect(modal).to have_selected_category(category)

    modal.select_category(changed_category)
    modal.close
    dialog = PageObjects::Components::Dialog.new

    expect(dialog).to be_open

    dialog.click_no

    expect(modal).to have_selected_category(changed_category)

    modal.back

    expect(modal).to have_focused_step(I18n.t("js.review.moderation_steps.action"))
    expect(modal).to have_action_title(I18n.t("admin_js.admin.user.suspend_modal_title"))
    expect(penalty_modal).to have_suspend_reason("Repeated personal attacks.")

    modal.continue

    expect(modal).to have_selected_category(changed_category)

    modal.click_previous_step

    expect(modal).to have_focused_step(I18n.t("js.review.moderation_steps.action"))
    expect(penalty_modal).to have_suspend_reason("Repeated personal attacks.")

    modal.continue

    expect(modal).to have_selected_category(changed_category)

    modal.close

    expect(dialog).to be_open

    dialog.click_yes

    expect(modal).to be_closed
    expect(review_page).to have_reviewable_with_pending_status(reviewable)
    expect(review_page).to have_no_note(note)

    review_page.select_bundled_action(reviewable, "post-agree_and_suspend", bundle_index: 1)
    penalty_modal.set_future_date("two_weeks")
    penalty_modal.fill_in_suspend_reason("Repeated personal attacks.")
    modal.continue

    expect(modal).to have_selected_category(category)

    modal.confirm(I18n.t("admin_js.admin.user.suspend"))

    expect(modal).to be_closed
    expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)

    page.refresh

    expect(review_page).to have_note(note)

    admin_user_page = PageObjects::Pages::AdminUser.new
    admin_user_page.visit(post.user)

    expect(admin_user_page).to have_suspension_reason("Repeated personal attacks.")
  end

  it "lets the author expand the selected rule in a hidden post notice" do
    Jobs.run_immediately!
    post = Fabricate(:post, topic:)
    flagger = Fabricate(:user, trust_level: TrustLevel[3])
    reviewable = PostActionCreator.create(flagger, post, :inappropriate).reviewable

    review_page.visit_reviewable(reviewable)
    review_page.select_bundled_action(reviewable, "post-agree_and_hide", bundle_index: 1)
    modal.confirm(I18n.t("js.dsa_statements.save"))

    expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)

    sign_in(post.user)
    visit("/")
    click_link(I18n.t("js.sidebar.sections.community.links.my_messages.content"))
    click_link(I18n.t("system_messages.post_hidden.subject_template"))

    topic_page = PageObjects::Pages::Topic.new
    flag_reason =
      ActionView::Base.full_sanitizer.sanitize(
        PrettyText.cook(I18n.t("flag_reasons.inappropriate", base_path: Discourse.base_path)),
      )
    expect(topic_page).to have_post_content(post_number: 1, content: flag_reason.strip)
    expect(topic_page).to have_collapsed_details(rule[:ground])
    topic_page.expand_details(rule[:ground])
    expect(topic_page).to have_post_content(post_number: 1, content: rule[:explanation])
  end

  it "classifies before editing, handling the review only after the edit is saved" do
    SiteSetting.dsa_community_rules = [
      rule,
      { ground: "No advertising", explanation: "Unsolicited advertising is not allowed." },
    ].to_json
    post = topic.first_post
    reviewable =
      Fabricate(:reviewable_flagged_post, target: post, target_created_by: post.user, topic:)

    review_page.visit_reviewable(reviewable)
    review_page.select_bundled_action(reviewable, "post-agree_and_edit", bundle_index: 1)

    edit_post = I18n.t("reviewables.actions.agree_and_edit.title")
    expect(modal).to have_action_title(edit_post)
    expect(modal).to have_steps(I18n.t("js.dsa_statements.title"), edit_post)
    expect(modal).to have_selected_rule(I18n.t("js.dsa_statements.rule_prompt"))

    modal.open_dsa_help

    expect(modal).to have_classification_help(dsa_help)

    category_help =
      ActionView::Base.full_sanitizer.sanitize(I18n.t("js.dsa_statements.category_help"))
    modal.hover_category_help

    expect(modal).to have_classification_help(category_help)

    modal.click_category_help

    expect(modal).to have_no_classification_help(category_help)
    expect(modal).to have_no_classification_menu

    modal.open_rule_menu

    expect(modal).to have_rule_option(rule[:ground], explanation: rule[:explanation])
    expect(modal).to have_rule_option(
      "No advertising",
      explanation: "Unsolicited advertising is not allowed.",
    )

    modal.close_rule_menu

    expect(modal).to have_no_classification_menu

    modal.confirm(I18n.t("js.review.continue_to_editor"))

    expect(modal).to have_accessible_field_description(
      "community_rule",
      I18n.t("js.form_kit.errors.required"),
      invalid: true,
    )

    modal.select_rule(rule[:ground])

    expect(modal).to have_selected_rule(rule[:ground])
    expect(modal).to have_accessible_selection("community_rule", rule[:ground])
    expect(page).to have_no_text(rule[:explanation])
    expect(modal).to have_selected_category(category)

    modal.confirm(I18n.t("js.review.continue_to_editor"))

    expect(modal).to be_closed
    expect(composer).to be_opened

    composer.fill_content("A correction that should be discarded.")
    composer.discard
    discard_modal = PageObjects::Modals::DiscardDraft.new

    expect(discard_modal).to be_open

    discard_modal.click_discard

    expect(composer).to be_closed
    expect(review_page).to have_reviewable_with_pending_status(reviewable)
    expect(review_page).to have_no_note(note)

    review_page.select_bundled_action(reviewable, "post-agree_and_edit", bundle_index: 1)
    modal.select_rule(rule[:ground])
    modal.confirm(I18n.t("js.review.continue_to_editor"))

    expect(composer).to be_opened

    composer.fill_content("A corrected contribution to the discussion.")
    composer.submit

    expect(composer).to be_closed
    expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)

    page.refresh

    expect(review_page).to have_note(note)
  end
end
