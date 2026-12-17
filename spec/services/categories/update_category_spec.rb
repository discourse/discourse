# frozen_string_literal: true

RSpec.describe Categories::UpdateCategory do
  describe ".call" do
    subject(:result) do
      described_class.call(
        params:,
        guardian:,
        category:,
        attributes:,
        log_attributes: attributes.dup,
      )
    end

    fab!(:admin)
    fab!(:moderator)
    fab!(:group)
    fab!(:category)

    let(:guardian) { admin.guardian }
    let(:attributes) { { name: "Renamed" }.with_indifferent_access }
    let(:acl_entries) { [{ type: :group, id: group.id, permission: "moderate" }] }
    let(:params) { { acl_entries: } }

    before { SiteSetting.enable_category_moderation_acl = true }

    context "when an admin sends an ACL while the ACL setting is off" do
      before { SiteSetting.enable_category_moderation_acl = false }

      it { is_expected.to fail_a_policy(:can_assign_moderation_acl) }

      it "changes nothing" do
        expect { result }.not_to change { AccessControlList.count }
        expect(category.reload.name).not_to eq("Renamed")
      end
    end

    context "when a non-admin sends an ACL" do
      let(:guardian) { moderator.guardian }

      before { Guardian.any_instance.stubs(:can_edit?).returns(true) }

      it { is_expected.to fail_a_policy(:can_assign_moderation_acl) }

      it "changes nothing" do
        expect { result }.not_to change { AccessControlList.count }
        expect(category.reload.name).not_to eq("Renamed")
      end
    end

    context "when acl_entries is omitted" do
      let(:params) { {} }

      it "saves the category without touching the ACL" do
        expect { result }.not_to change { AccessControlList.count }
        expect(result).to run_successfully
        expect(category.reload.name).to eq("Renamed")
      end
    end

    context "when acl_entries is given" do
      it "saves the category and the ACL together" do
        expect(result).to run_successfully
        expect(category.reload.name).to eq("Renamed")
        expect(category.permission_acl.group_has_permission?(group, "moderate")).to eq(true)
      end
    end

    context "when the ordinary save fails" do
      let(:attributes) { { name: "" }.with_indifferent_access }

      it "rolls the ACL back" do
        expect(result).to fail_a_step(:save_category)
        expect(AccessControlList.where(target: category)).to be_empty
      end
    end

    context "when the ACL would be rejected" do
      let(:acl_entries) do
        [{ type: :group, id: Group::AUTO_GROUPS[:trust_level_0], permission: "moderate" }]
      end
      let(:params) { { acl_entries:, category_type_site_settings: { "some_setting" => "value" } } }
      let(:attributes) { { name: "Renamed", position: 0 }.with_indifferent_access }

      before do
        Category.where.not(id: category.id).update_all("position = position + 1")
        category.update_columns(position: 5)
        SiteSetting::Update.expects(:call).never
      end

      it { is_expected.to fail_a_step(:ensure_acl_assignable) }

      it "fails before moving the category or changing site settings" do
        result
        expect(category.reload.position).to eq(5)
        expect(category.name).not_to eq("Renamed")
        expect(AccessControlList.where(target: category)).to be_empty
      end
    end

    context "when the ACL names a grantee that does not exist" do
      let(:acl_entries) do
        [{ type: :user, id: User.maximum(:id).to_i + 100, permission: "moderate" }]
      end

      it { is_expected.to fail_a_step(:ensure_acl_assignable) }
    end

    context "when a nested service returns a failure" do
      let(:params) { { category_type_site_settings: { "some_setting" => "value" } } }

      before { SiteSetting::Update.stubs(:call).returns(stub(failure?: true)) }

      it "still saves the category" do
        expect(result).to run_successfully
        expect(category.reload.name).to eq("Renamed")
      end
    end

    context "when the ACL is invalid" do
      let(:acl_entries) do
        [
          { type: :group, id: group.id, permission: "moderate" },
          { type: :group, id: group.id, permission: "manage_private_spaces" },
        ]
      end

      it { is_expected.to fail_a_contract }

      it "does not save the category" do
        result
        expect(category.reload.name).not_to eq("Renamed")
      end
    end
  end
end
