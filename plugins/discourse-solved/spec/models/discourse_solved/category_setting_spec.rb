# frozen_string_literal: true

RSpec.describe DiscourseSolved::CategorySetting do
  fab!(:category)

  describe "validations" do
    it "requires a category" do
      setting = described_class.new
      expect(setting).not_to be_valid
      expect(setting.errors[:category]).to be_present
    end

    it "enforces uniqueness of category_id" do
      described_class.create!(category:)
      duplicate = described_class.new(category:)

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:category_id]).to be_present
    end

    it "validates auto_close_hours bounds and integer type" do
      expect(described_class.new(category:, auto_close_hours: 0)).to be_valid
      expect(
        described_class.new(category:, auto_close_hours: DiscourseSolved::MAX_AUTO_CLOSE_HOURS),
      ).to be_valid
      expect(described_class.new(category:, auto_close_hours: -1)).not_to be_valid
      expect(
        described_class.new(category:, auto_close_hours: DiscourseSolved::MAX_AUTO_CLOSE_HOURS + 1),
      ).not_to be_valid
      expect(described_class.new(category:, auto_close_hours: 1.5)).not_to be_valid
    end

    it "rejects nil boolean settings" do
      %i[
        enable_accepted_answers
        notify_on_staff_accept_solved
        empty_box_on_unsolved
        shared_issues_enabled
      ].each do |attr|
        setting = described_class.new(category:, attr => nil)
        expect(setting).not_to be_valid
        expect(setting.errors[attr]).to be_present
      end
    end
  end

  describe "Category integration" do
    it "returns default values without persisting a row when no setting exists" do
      expect(category.solved_category_setting).to be_nil
      expect(category.enable_accepted_answers?).to eq(false)
      expect(category.notify_on_staff_accept_solved?).to eq(false)
      expect(category.empty_box_on_unsolved?).to eq(false)
      expect(category.shared_issues_enabled?).to eq(true)
      expect(category.solved_auto_close_hours).to eq(0)

      expect { category.save! }.not_to change { described_class.count }
    end

    it "reads from the cache without querying per category when the association is not loaded" do
      other_category = Fabricate(:category)
      described_class.create!(
        category:,
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
        auto_close_hours: 24,
      )

      # Warm cache
      expect(DiscourseSolved::AcceptedAnswerCache.allowed?(category.id)).to eq(true)

      unloaded = Category.where(id: [category.id, other_category.id]).index_by(&:id)

      queries =
        track_sql_queries do
          expect(unloaded[category.id].enable_accepted_answers?).to eq(true)
          expect(unloaded[category.id].notify_on_staff_accept_solved?).to eq(true)
          expect(unloaded[category.id].empty_box_on_unsolved?).to eq(true)
          expect(unloaded[category.id].shared_issues_enabled?).to eq(false)
          expect(unloaded[category.id].solved_auto_close_hours).to eq(24)
          expect(unloaded[other_category.id].enable_accepted_answers?).to eq(false)
          expect(unloaded[other_category.id].shared_issues_enabled?).to eq(true)
          expect(unloaded[other_category.id].solved_auto_close_hours).to eq(0)
        end

      expect(queries).to be_empty
    end

    it "persists changes made via Category setters and reflects them immediately on reads" do
      # Warm the cache with defaults first so read-after-write consistency is verified.
      expect(DiscourseSolved::AcceptedAnswerCache.allowed?(category.id)).to eq(false)

      category.enable_accepted_answers = true
      category.notify_on_staff_accept_solved = "true"
      category.empty_box_on_unsolved = true
      category.shared_issues_enabled = "false"
      category.solved_auto_close_hours = 72
      category.save!

      expect(category.enable_accepted_answers?).to eq(true)
      expect(category.notify_on_staff_accept_solved?).to eq(true)
      expect(category.empty_box_on_unsolved?).to eq(true)
      expect(category.shared_issues_enabled?).to eq(false)
      expect(category.solved_auto_close_hours).to eq(72)

      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
        auto_close_hours: 72,
      )

      category.enable_accepted_answers = false
      category.solved_auto_close_hours = DiscourseSolved::MAX_AUTO_CLOSE_HOURS + 100
      category.save!

      expect(category.enable_accepted_answers?).to eq(false)
      expect(category.solved_auto_close_hours).to eq(DiscourseSolved::MAX_AUTO_CLOSE_HOURS)
      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: false,
        auto_close_hours: DiscourseSolved::MAX_AUTO_CLOSE_HOURS,
      )
    end

    it "reflects uncommitted writes on the same category instance inside a transaction" do
      expect(DiscourseSolved::AcceptedAnswerCache.allowed?(category.id)).to eq(false)

      ActiveRecord::Base.transaction(requires_new: true) do
        category.enable_accepted_answers = true
        category.solved_auto_close_hours = 36
        category.save!

        expect(category.enable_accepted_answers?).to eq(true)
        expect(category.solved_auto_close_hours).to eq(36)
      end

      expect(Category.find(category.id).enable_accepted_answers?).to eq(true)
      expect(Category.find(category.id).solved_auto_close_hours).to eq(36)
    end

    it "persists settings assigned on an unsaved Category" do
      new_category = Category.new(name: "Unsaved Solved Category", user: Fabricate(:user))
      new_category.enable_accepted_answers = true
      new_category.solved_auto_close_hours = 12
      expect(new_category.enable_accepted_answers?).to eq(true)
      expect(new_category.solved_auto_close_hours).to eq(12)

      new_category.save!

      expect(new_category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: true,
        auto_close_hours: 12,
      )
    end

    it "removes the settings row when the category is destroyed" do
      described_class.create!(category:, enable_accepted_answers: true)
      expect { category.destroy! }.to change { described_class.count }.by(-1)
    end
  end

  describe "legacy custom fields" do
    it "are not stored when a new category is created with them" do
      new_category = Category.new(name: "Legacy fields", user: Fabricate(:user))
      new_category.custom_fields["enable_accepted_answers"] = "true"
      new_category.save!

      expect(CategoryCustomField.where(category: new_category)).to be_empty
    end

    it "keeps rows the post-deploy migrations have not processed yet" do
      row = CategoryCustomField.create!(category:, name: "enable_accepted_answers", value: "true")

      category.reload
      category.custom_fields["unrelated_field"] = "keep"
      category.save!

      expect(CategoryCustomField.exists?(row.id)).to eq(true)
    end
  end
end
