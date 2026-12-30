# frozen_string_literal: true

RSpec.describe DiscoursePolicy::PolicyMarkup do
  before { enable_current_plugin }

  describe ".mentions_policy_for?" do
    it "finds the groups of a tag however its line is written" do
      lines = [
        "[policy group=team add-users-to-group=staff_room]",
        "[POLICY add-users-to-group='Staff_Room' groups=\"other,team\"]",
        "[policy group=team x=&#10; add-users-to-group=staff_room]",
        "[policy group=team x=&#xD800; add-users-to-group=staff_room]",
        "[policy\u00A0group=team\uFEFFadd-users-to-group=staff_room]",
        "\\[policy group=team add-users-to-group=staff\\_room\\]",
        "&#91;policy group=team add-users-to-group=staff_room&#93;",
      ]

      missed =
        lines.reject { |line| described_class.mentions_policy_for?(line, %w[team staff_room]) }

      expect(missed).to be_empty
    end

    it "does not match a tag that names only some of the groups" do
      raw = "staff_room\n[policy group=team]\nstaff_room\n[/policy]"

      expect(described_class.mentions_policy_for?(raw, %w[team staff_room])).to eq(false)
    end
  end
end
