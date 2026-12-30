# frozen_string_literal: true

RSpec.describe "Suggested edits post edit hook" do
  fab!(:editor, :admin)
  fab!(:suggester, :user)
  fab!(:post) { Fabricate(:post, raw: "Original content here.\n") }

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.editing_grace_period = 0
  end

  def create_suggestion(raw = "Suggested content here.\n")
    suggestion =
      Fabricate(
        :suggested_edit,
        post: post,
        user: suggester,
        raw_suggestion: raw,
        base_post_version: post.version,
      )

    SuggestedEdits::ChangeExtractor
      .call(original_raw: post.raw, new_raw: raw)
      .each { |change| suggestion.edit_changes.create!(change) }

    suggestion.reload
  end

  it "marks outdated suggestions stale and bumps their updated_at" do
    upload = Fabricate(:upload)
    suggestion = create_suggestion("Suggested content ![image](#{upload.short_url})")
    suggestion.update_column(:updated_at, 1.hour.ago)
    original_updated_at = suggestion.updated_at

    messages =
      MessageBus.track_publish("/suggested-edits/topic/#{post.topic_id}") do
        PostRevisor.new(post, post.topic).revise!(editor, raw: "Revised content here.\n")
      end
    suggestion.reload

    expect(messages.map(&:data)).to contain_exactly(
      { type: "suggested_edits_changed", pending_count: 0 },
      { type: "suggested_edit_resolved", suggestion_id: suggestion.id },
    )
    expect(post.reload.version).to be > suggestion.base_post_version
    expect(suggestion).to be_stale
    expect(suggestion.upload_references).to be_empty
    expect(suggestion.updated_at).to be > original_updated_at
  end

  it "marks suggestions stale when a grace-period edit changes the raw but not the version" do
    SiteSetting.editing_grace_period = 1.hour.to_i
    suggestion = create_suggestion

    expect {
      PostRevisor.new(post, post.topic).revise!(post.user, raw: "Original reworded content here.")
    }.not_to change { post.reload.version }

    expect(suggestion.reload).to be_stale
  end
end
