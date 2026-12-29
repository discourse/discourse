# frozen_string_literal: true

RSpec.describe SuggestedEdit do
  fab!(:user)
  fab!(:post)

  describe "associations" do
    it "orders changes by position" do
      suggested_edit = Fabricate(:suggested_edit, post: post, user: user)
      later_change = Fabricate(:suggested_edit_change, suggested_edit: suggested_edit, position: 2)
      earlier_change =
        Fabricate(:suggested_edit_change, suggested_edit: suggested_edit, position: 1)

      expect(suggested_edit.edit_changes).to eq([earlier_change, later_change])
    end

    it "destroys changes when destroyed" do
      suggested_edit = Fabricate(:suggested_edit, post: post, user: user)
      Fabricate(:suggested_edit_change, suggested_edit: suggested_edit)

      expect { suggested_edit.destroy! }.to change { SuggestedEditChange.count }.by(-1)
    end
  end

  describe "upload references" do
    it "keeps only the uploads in the latest pending text" do
      original = Fabricate(:upload)
      replacement = Fabricate(:upload)
      suggestion = Fabricate(:suggested_edit, raw_suggestion: "![old](#{original.short_url})")

      expect(suggestion.upload_references.pluck(:upload_id)).to eq([original.id])

      suggestion.update!(raw_suggestion: "![new](#{replacement.short_url})")
      expect(suggestion.upload_references.pluck(:upload_id)).to eq([replacement.id])

      suggestion.dismissed!
      expect(suggestion.upload_references).to be_empty
    end
  end

  describe "validations" do
    it "rejects a second pending suggestion for the same post and user" do
      Fabricate(:suggested_edit, post: post, user: user, status: :pending)
      duplicate = Fabricate.build(:suggested_edit, post: post, user: user, status: :pending)

      expect(duplicate).not_to be_valid
      expect(duplicate.errors.full_messages).to include(
        I18n.t("suggested_edits.errors.already_pending"),
      )
    end
  end
end
