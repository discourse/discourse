# frozen_string_literal: true

describe "AddUserToGroupThroughCustomField" do
  fab!(:user_1, :user)
  fab!(:user_2, :user)
  fab!(:target_group) { Fabricate(:group, full_name: "Groupity Group") }
  fab!(:user_field) do
    Fabricate(:user_field, name: "groupity_group", field_type: "text", description: "a nice field")
  end

  fab!(:automation) { Fabricate(:automation, script: "add_user_to_group_through_custom_field") }

  before do
    automation.upsert_field!(
      "custom_field_name",
      "custom_field",
      { value: user_field.id },
      target: "script",
    )
  end

  context "with no matching user custom fields" do
    it "leaves both users outside the target group" do
      expect(user_1.in_any_groups?([target_group.id])).to eq(false)
      expect(user_2.in_any_groups?([target_group.id])).to eq(false)

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(false)
      expect(user_2.reload.in_any_groups?([target_group.id])).to eq(false)
    end
  end

  context "with one matching user" do
    before do
      UserCustomField.create!(
        user_id: user_1.id,
        name: "user_field_#{user_field.id}",
        value: target_group.full_name,
      )
    end

    it "adds only the matching user to the target group" do
      expect(user_1.in_any_groups?([target_group.id])).to eq(false)
      expect(user_2.in_any_groups?([target_group.id])).to eq(false)

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(true)
      expect(user_2.reload.in_any_groups?([target_group.id])).to eq(false)
    end
  end

  context "when the field value is the full name of an automatic group" do
    before do
      Group.refresh_automatic_groups!
      UserCustomField.create!(
        user_id: user_1.id,
        name: "user_field_#{user_field.id}",
        value: Group[:admins].full_name,
      )
    end

    it "does not add the user to the automatic group" do
      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(user_1.reload.groups).not_to include(Group[:admins])
    end
  end

  context "with empty field value" do
    before do
      UserCustomField.create!(user_id: user_1.id, name: "user_field_#{user_field.id}", value: "")
    end

    it "does not add user to groups with empty fullnames" do
      empty_fullname_group1 = Fabricate(:group, full_name: "")
      empty_fullname_group2 = Fabricate(:group, full_name: "")

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(user_1.reload.in_any_groups?([empty_fullname_group1.id])).to eq(false)
      expect(user_1.reload.in_any_groups?([empty_fullname_group2.id])).to eq(false)
    end
  end

  context "when group is already present" do
    before { target_group.add(user_1) }

    it "preserves existing group membership" do
      expect(user_1.in_any_groups?([target_group.id])).to eq(true)
      expect(user_2.in_any_groups?([target_group.id])).to eq(false)

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(true)
      expect(user_2.reload.in_any_groups?([target_group.id])).to eq(false)
    end
  end

  context "with user_first_logged_in trigger" do
    fab!(:automation) { Fabricate(:automation, script: "add_user_to_group_through_custom_field") }

    context "with existing custom fields" do
      before do
        UserCustomField.create!(
          user_id: user_1.id,
          name: "user_field_#{user_field.id}",
          value: target_group.full_name,
        )
      end

      it "adds the user to the group" do
        automation.trigger!(
          "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
          "user" => user_1,
        )

        expect(user_1.reload.in_any_groups?([target_group.id])).to eq(true)
      end
    end

    context "with non existing/matching custom fields" do
      it "does nothing" do
        expect {
          automation.trigger!(
            "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
            "user" => user_1,
          )
        }.not_to change { user_1.reload.belonging_to_group_ids.length }
      end
    end

    context "when the field value is the full name of an automatic group" do
      before do
        Group.refresh_automatic_groups!
        UserCustomField.create!(
          user_id: user_1.id,
          name: "user_field_#{user_field.id}",
          value: Group[:admins].full_name,
        )
      end

      it "does not add the user to the automatic group" do
        automation.trigger!(
          "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
          "user" => user_1,
        )

        expect(user_1.reload.groups).not_to include(Group[:admins])
      end
    end

    context "with non existing target group" do
      before do
        UserCustomField.create!(
          user_id: user_1.id,
          name: "user_field_#{user_field.id}",
          value: "xx",
        )
      end

      it "does nothing" do
        expect {
          automation.trigger!(
            "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
            "user" => user_1,
          )
        }.not_to change { user_1.reload.belonging_to_group_ids.length }
      end
    end
  end

  context "when validating stored values against the configured user field" do
    it "ignores unlisted dropdown values on both triggers and grants valid options" do
      dropdown_field =
        Fabricate(:user_field, field_type: "dropdown").tap do |field|
          field.user_field_options.create!(value: "Engineering")
        end
      engineering_group = Fabricate(:group, full_name: "Engineering")

      automation.upsert_field!(
        "custom_field_name",
        "custom_field",
        { value: dropdown_field.id },
        target: "script",
      )
      UserCustomField.create!(
        user_id: user_1.id,
        name: "user_field_#{dropdown_field.id}",
        value: target_group.full_name,
      )
      UserCustomField.create!(
        user_id: user_2.id,
        name: "user_field_#{dropdown_field.id}",
        value: "Engineering",
      )

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)
      automation.trigger!(
        "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
        "user" => user_1,
      )
      automation.trigger!(
        "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
        "user" => user_2,
      )

      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(false)
      expect(user_2.reload.in_any_groups?([engineering_group.id])).to eq(true)
    end

    it "grants all allowed multiselect values on both triggers while ignoring unlisted values" do
      multiselect_field =
        Fabricate(:user_field, field_type: "multiselect").tap do |field|
          field.user_field_options.create!(value: "Research, Europe")
          field.user_field_options.create!(value: "Contractors")
        end
      research_group = Fabricate(:group, full_name: "Research, Europe")
      contractors_group = Fabricate(:group, full_name: "Contractors")

      automation.upsert_field!(
        "custom_field_name",
        "custom_field",
        { value: multiselect_field.id },
        target: "script",
      )
      [user_1, user_2].each do |member|
        [target_group.full_name, "Research, Europe", "Contractors"].each do |value|
          UserCustomField.create!(
            user_id: member.id,
            name: "user_field_#{multiselect_field.id}",
            value: value,
          )
        end
      end

      automation.trigger!(
        "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
        "user" => user_1,
      )
      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(false)
      expect(user_1.in_any_groups?([research_group.id])).to eq(true)
      expect(user_1.in_any_groups?([contractors_group.id])).to eq(true)

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)
      expect(user_2.reload.in_any_groups?([target_group.id])).to eq(false)
      expect(user_2.in_any_groups?([research_group.id])).to eq(true)
      expect(user_2.in_any_groups?([contractors_group.id])).to eq(true)
    end

    it "does not grant membership when the configured user field has been deleted" do
      dropdown_field = Fabricate(:user_field, field_type: "dropdown")
      automation.upsert_field!(
        "custom_field_name",
        "custom_field",
        { value: dropdown_field.id },
        target: "script",
      )
      UserCustomField.create!(
        user_id: user_1.id,
        name: "user_field_#{dropdown_field.id}",
        value: target_group.full_name,
      )
      dropdown_field.destroy!

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)
      automation.trigger!(
        "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
        "user" => user_1,
      )

      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(false)
    end

    it "skips ambiguous group full names even when the user already belongs to one" do
      dropdown_field =
        Fabricate(:user_field, field_type: "dropdown").tap do |field|
          field.user_field_options.create!(value: "Shared Name")
        end
      group_a = Fabricate(:group, full_name: "Shared Name")
      group_b = Fabricate(:group, full_name: "Shared Name")
      group_a.add(user_1)

      automation.upsert_field!(
        "custom_field_name",
        "custom_field",
        { value: dropdown_field.id },
        target: "script",
      )
      UserCustomField.create!(
        user_id: user_1.id,
        name: "user_field_#{dropdown_field.id}",
        value: "Shared Name",
      )

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)
      automation.trigger!(
        "kind" => DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN,
        "user" => user_1,
      )

      expect(user_1.reload.in_any_groups?([group_b.id])).to eq(false)
    end

    it "does not grant membership for non-numeric values on a number user field" do
      number_field = Fabricate(:user_field, field_type: "number")
      automation.upsert_field!(
        "custom_field_name",
        "custom_field",
        { value: number_field.id },
        target: "script",
      )
      UserCustomField.create!(
        user_id: user_1.id,
        name: "user_field_#{number_field.id}",
        value: target_group.full_name,
      )

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(false)
    end
  end

  context "with many users and groups" do
    fab!(:bangalore) { Fabricate(:group, full_name: "Bangalore, India") }
    fab!(:dublin) { Fabricate(:group, full_name: "Dublin, Ireland") }
    fab!(:iowa) { Fabricate(:group, full_name: "Iowa") }
    fab!(:missouri) { Fabricate(:group, full_name: "Missouri") }

    fab!(:user1, :user)
    fab!(:user2, :user)
    fab!(:user3, :user)
    fab!(:user4, :user)
    fab!(:user5, :user)
    fab!(:user6, :user)

    before do
      [
        [user1, "Dublin, Ireland"],
        [user4, "Iowa"],
        [user2, "Bangalore, India"],
        [user5, ""],
        [user6, "Missouri"],
        [user3, "Bangalore, India"],
      ].each do |user, location|
        UserCustomField.create!(user: user, name: "user_field_#{user_field.id}", value: location)
      end
    end

    it "adds users to their intended groups" do
      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(bangalore.users).to match_array([user2, user3])
      expect(dublin.users).to eq([user1])
      expect(iowa.users).to eq([user4])
      expect(missouri.users).to eq([user6])
    end
  end

  context "with a custom field name containing SQL metacharacters" do
    before do
      automation
        .fields
        .find_by!(name: "custom_field_name")
        .update_column(:metadata, { "value" => "O'Brien" })
      UserCustomField.create!(
        user_id: user_1.id,
        name: "user_field_O'Brien",
        value: target_group.full_name,
      )
      UserCustomField.create!(
        user_id: user_2.id,
        name: "user_field_#{user_field.id}",
        value: target_group.full_name,
      )
    end

    it "ignores nonexistent custom field ids without raising" do
      expect {
        automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)
      }.not_to raise_error

      expect(user_1.reload.in_any_groups?([target_group.id])).to eq(false)
      expect(user_2.reload.in_any_groups?([target_group.id])).to eq(false)
    end
  end
end
