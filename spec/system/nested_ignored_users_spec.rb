# frozen_string_literal: true

RSpec.describe "Nested view ignored users" do
  fab!(:viewer) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:ignored_author) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic) { Fabricate(:topic, user: viewer) }
  fab!(:op) { Fabricate(:post, topic: topic, user: viewer, post_number: 1) }

  fab!(:ignored_reply) do
    Fabricate(
      :post,
      topic: topic,
      user: ignored_author,
      reply_to_post_number: 1,
      raw: "Secret reply content from an ignored user",
    )
  end

  let(:nested_view) { PageObjects::Pages::NestedView.new }

  before do
    SiteSetting.nested_replies_enabled = true
    Fabricate(:nested_topic, topic: topic)
    Fabricate(:ignored_user, user: viewer, ignored_user: ignored_author)
    sign_in(viewer)
  end

  it "hides an ignored reply behind a placeholder until the reader clicks the eye-slash avatar" do
    nested_view.visit_nested(topic)

    expect(nested_view).to have_ignored_placeholder_for(ignored_reply)
    expect(page).to have_no_content(ignored_reply.raw)

    nested_view.click_reveal_ignored(ignored_reply)

    expect(nested_view).to have_no_ignored_placeholder_for(ignored_reply)
    expect(page).to have_css(
      "[data-post-number='#{ignored_reply.post_number}']",
      text: "Secret reply content from an ignored user",
    )
  end

  it "does not render an ignored placeholder for the OP even if the OP author is ignored" do
    op.update!(user: ignored_author)

    nested_view.visit_nested(topic)

    expect(nested_view).to have_no_ignored_placeholder_for(op)
  end
end
