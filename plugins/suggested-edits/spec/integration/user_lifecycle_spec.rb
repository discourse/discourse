# frozen_string_literal: true

RSpec.describe "Suggested edits when users are removed" do
  fab!(:admin)
  fab!(:suggester, :user)
  fab!(:post)
  fab!(:suggestion) { Fabricate(:suggested_edit_with_changes, post: post, user: suggester) }

  before { SiteSetting.suggested_edits_enabled = true }

  it "deletes a destroyed user's suggestions" do
    expect { UserDestroyer.new(admin).destroy(suggester) }.to change {
      SuggestedEdit.where(user_id: suggester.id).count
    }.from(1).to(0)
  end

  describe "merging users" do
    fab!(:target_user, :user)

    it "moves suggestions and approvals to the target user" do
      reviewed =
        Fabricate(:suggested_edit, status: :applied, applied_by: suggester, applied_at: 1.day.ago)

      UserMerger.new(suggester, target_user, admin).merge!

      expect(suggestion.reload).to have_attributes(user_id: target_user.id, status: "pending")
      expect(reviewed.reload.applied_by_id).to eq(target_user.id)
    end

    it "moves suggestions while the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false

      UserMerger.new(suggester, target_user, admin).merge!

      expect(suggestion.reload.user_id).to eq(target_user.id)
    end

    it "withdraws a suggestion when the target already has a pending one on the same post" do
      upload = Fabricate(:upload)
      raw = "An image ![image](#{upload.short_url})"
      suggestion.update!(raw_suggestion: raw)
      kept = Fabricate(:suggested_edit, post: post, user: target_user, raw_suggestion: raw)

      messages =
        MessageBus.track_publish("/suggested-edits/topic/#{post.topic_id}") do
          UserMerger.new(suggester, target_user, admin).merge!
        end

      expect(messages.map(&:data)).to eq([{ type: "suggested_edits_changed", pending_count: 1 }])

      expect(suggestion.reload).to have_attributes(user_id: target_user.id, status: "withdrawn")
      expect(kept.reload).to be_pending
      expect(upload.upload_references.pluck(:target_id)).to eq([kept.id])
    end
  end
end
