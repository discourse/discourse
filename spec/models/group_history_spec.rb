# frozen_string_literal: true

RSpec.describe GroupHistory do
  fab!(:group_history)

  let(:other_group_history) do
    Fabricate(
      :group_history,
      action: GroupHistory.actions[:remove_user_from_group],
      group: group_history.group,
    )
  end

  describe ".with_filters" do
    it "returns the expected records" do
      expect(described_class.with_filters(group_history.group)).to eq([group_history])
    end

    it "filters by action correctly" do
      other_group_history

      expect(
        described_class.with_filters(group_history.group, action: GroupHistory.actions[3]),
      ).to eq([other_group_history])
    end

    it "filters by subject correctly" do
      other_group_history.update!(subject: "test")

      expect(described_class.with_filters(group_history.group, subject: "test")).to eq(
        [other_group_history],
      )
    end

    it "matches partial subjects case insensitively and treats wildcards literally" do
      group_history.update!(subject: "members_visibility_level")
      other_group_history.update!(subject: "visibilityXlevel")

      expect(
        described_class.with_filters(group_history.group, subject_contains: "VISIBILITY_"),
      ).to eq([group_history])
      expect(described_class.with_filters(group_history.group, subject_contains: "%")).to be_empty
    end

    it "allows either date boundary and excludes the start of the following day" do
      start_date = "2026-04-01T00:00:00+10:00"
      end_date = "2026-04-02T00:00:00+10:00"
      group_history.update!(created_at: start_date)
      other_group_history.update!(created_at: end_date)
      earlier =
        Fabricate(
          :group_history,
          group: group_history.group,
          created_at: Time.iso8601(start_date) - 1.second,
        )

      expect(described_class.with_filters(group_history.group, start_date:)).to eq(
        [other_group_history, group_history],
      )
      expect(described_class.with_filters(group_history.group, end_date:)).to eq(
        [group_history, earlier],
      )
      expect(described_class.with_filters(group_history.group, start_date:, end_date:)).to eq(
        [group_history],
      )
    end

    it "combines multiple filters correctly" do
      group_history.update!(action: GroupHistory.actions[:remove_user_from_group])
      other_group_history.update!(subject: "test")

      expect(
        described_class.with_filters(
          group_history.group,
          action: GroupHistory.actions[3],
          subject: "test",
        ),
      ).to eq([other_group_history])
    end

    it "filters by target_user and acting_user correctly" do
      group_history
      other_group_history

      group_history_3 =
        Fabricate(
          :group_history,
          group: group_history.group,
          acting_user: other_group_history.acting_user,
          target_user: other_group_history.target_user,
          action: GroupHistory.actions[:remove_user_as_group_owner],
        )

      expect(
        described_class.with_filters(
          group_history.group,
          target_user: other_group_history.target_user.username,
        ).sort,
      ).to eq([other_group_history, group_history_3])

      expect(
        described_class.with_filters(
          group_history.group,
          acting_user: group_history.acting_user.username,
        ),
      ).to eq([group_history])

      expect(
        described_class.with_filters(
          group_history.group,
          acting_user: group_history_3.acting_user.username.upcase,
          target_user: other_group_history.target_user.username.upcase,
        ).sort,
      ).to eq([other_group_history, group_history_3])
    end
  end
end
