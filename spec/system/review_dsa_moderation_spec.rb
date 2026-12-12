# frozen_string_literal: true

describe "Classifying reviewable moderation" do
  fab!(:admin)
  fab!(:topic, :topic_with_op)

  let(:review_page) { PageObjects::Pages::Review.new }
  let(:modal) { PageObjects::Modals::DsaModeration.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:rule) { { ground: "Be respectful", explanation: "Personal attacks are not allowed." } }
  let(:category) { "Other violation of terms and conditions" }
  let(:changed_category) { "Scams and fraud" }

  let(:note) do
    "Classified this moderation decision for DSA reporting. Community rule: #{rule[:ground]} Category: #{category}"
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

    expect(review_page).to have_context_question(reviewable, "Is this post inappropriate?")
    expect(review_page).to have_no_standalone_classification

    review_page.select_bundled_action(reviewable, "post-agree_and_suspend", bundle_index: 1)

    expect(modal).to have_action_title("Suspend User")
    expect(modal).to have_cancel_button
    expect(review_page).to have_context_question(reviewable, "Is this post inappropriate?")

    penalty_modal.set_future_date("two_weeks")

    expect(modal).to have_disabled_continue

    penalty_modal.fill_in_suspend_reason("Repeated personal attacks.")
    modal.continue

    expect(modal).to have_action_title("Suspend User")
    expect(modal).to have_classification
    expect(modal).to have_selected_rule(rule[:ground])
    expect(modal).to have_focused_step("DSA classification")
    expect(modal).to have_no_cancel_button

    modal.open_dsa_help

    expect(modal).to have_classification_help(
      "The EU Digital Services Act asks platforms to record why content was moderated.",
    )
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

    expect(modal).to have_focused_step("Action details")
    expect(modal).to have_action_title("Suspend User")
    expect(penalty_modal).to have_suspend_reason("Repeated personal attacks.")

    modal.continue

    expect(modal).to have_selected_category(changed_category)

    modal.click_previous_step

    expect(modal).to have_focused_step("Action details")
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

    modal.confirm("Suspend")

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
    modal.confirm("Save classification")

    expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)

    sign_in(post.user)
    visit("/")
    click_link("My messages")
    click_link("Post hidden by community flags")

    topic_page = PageObjects::Pages::Topic.new
    expect(topic_page).to have_post_content(post_number: 1, content: "flagged as inappropriate")
    expect(topic_page).to have_collapsed_details(rule[:ground])
    topic_page.expand_details(rule[:ground])
    expect(topic_page).to have_post_content(post_number: 1, content: rule[:explanation])
  end

  shared_examples "classifying before editing" do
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

      expect(modal).to have_action_title("Edit post")
      expect(modal).to have_steps("DSA classification", "Edit post")
      expect(modal).to have_no_selected_rule

      modal.open_dsa_help

      expect(modal).to have_classification_help(
        "The EU Digital Services Act asks platforms to record why content was moderated.",
      )

      category_help =
        "Select the EU Digital Services Act category that best describes the violation."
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

      modal.confirm("Continue to editor")

      expect(modal).to have_accessible_field_description(
        "community_rule",
        "Required",
        invalid: true,
      )

      modal.select_rule(rule[:ground])

      expect(modal).to have_selected_rule(rule[:ground])
      expect(modal).to have_accessible_selection("community_rule", rule[:ground])
      expect(page).to have_no_text(rule[:explanation])
      expect(modal).to have_selected_category(category)

      modal.confirm("Continue to editor")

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
      modal.confirm("Continue to editor")

      expect(composer).to be_opened

      composer.fill_content("A corrected contribution to the discussion.")
      composer.submit

      expect(composer).to be_closed
      expect(review_page).to have_reviewable_with_problem_confirmed_status(reviewable)

      page.refresh

      expect(review_page).to have_note(note)
    end
  end

  include_examples "classifying before editing"

  context "with the new select controls" do
    with_select_controls(true)

    include_examples "classifying before editing"
  end
end
