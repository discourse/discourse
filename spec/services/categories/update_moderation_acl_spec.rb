# frozen_string_literal: true

RSpec.describe Categories::UpdateModerationAcl do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:category_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:admin)
    fab!(:moderator)
    fab!(:group)
    fab!(:grantee, :user)
    fab!(:category)

    let(:acl_entries) do
      [
        { type: :group, id: group.id, permission: "moderate" },
        { type: :user, id: grantee.id, permission: "manage_private_spaces" },
      ]
    end
    let(:params) { { category_id: category.id, acl_entries: } }
    let(:dependencies) { { guardian: admin.guardian } }

    before { SiteSetting.enable_category_moderation_acl = true }

    context "when the ACL setting is off" do
      before { SiteSetting.enable_category_moderation_acl = false }

      it { is_expected.to fail_a_policy(:can_assign_moderation_acl) }

      it "does not write anything" do
        expect { result }.not_to change { AccessControlList.count }
      end
    end

    context "when the contract is invalid" do
      let(:params) { { category_id: nil, acl_entries: } }

      it { is_expected.to fail_a_contract }
    end

    context "when the category does not exist" do
      let(:params) { { category_id: -999, acl_entries: } }

      it { is_expected.to fail_to_find_a_model(:category) }
    end

    context "when the actor is not an admin" do
      let(:dependencies) { { guardian: moderator.guardian } }

      it { is_expected.to fail_a_policy(:can_assign_moderation_acl) }

      it "does not write anything" do
        expect { result }.not_to change { AccessControlList.count }
      end
    end

    context "when an entry applies to children" do
      let(:acl_entries) do
        [{ type: :group, id: group.id, permission: "moderate", apply_to_children: true }]
      end

      it "stores the propagation flag" do
        expect(result).to be_a_success
        acl =
          AccessControlList.where(target: category).target_acl(category, include_propagation: true)
        expect(acl.permission_lookup.dig("moderate", :propagating_group_ids)).to eq([group.id])
      end
    end

    context "when the actor is an admin" do
      it { is_expected.to run_successfully }

      it "stores direct and group grants on the category only" do
        other_category = Fabricate(:category)
        result

        acl = category.reload.permission_acl
        expect(acl.group_has_permission?(group, "moderate")).to eq(true)
        expect(acl.user_has_permission?(grantee, "manage_private_spaces")).to eq(true)
        expect(other_category.permission_acl.permission_lookup).to be_empty
      end

      it "seeds the system user as the sole owner" do
        result

        expect(category.reload.permission_acl.permission_user_ids(Acl::Permissions::OWNER)).to eq(
          [Discourse::SYSTEM_USER_ID],
        )
      end

      it "keeps the system owner when the assignment is replaced" do
        described_class.call(params:, guardian: admin.guardian)
        described_class.call(params: params.merge(acl_entries: []), guardian: admin.guardian)

        acl = category.reload.permission_acl
        expect(acl.permission_user_ids(Acl::Permissions::OWNER)).to eq([Discourse::SYSTEM_USER_ID])
        expect(acl.permission_group_ids("moderate")).to be_empty
      end
    end

    context "when one grantee appears with two levels" do
      let(:acl_entries) do
        [
          { type: :user, id: grantee.id, permission: "moderate" },
          { type: :user, id: grantee.id, permission: "manage_private_spaces" },
        ]
      end

      it { is_expected.to fail_a_contract }
    end

    context "when a grantee is assigned a level that conflicts with its mandatory grant" do
      let(:acl_entries) { [{ type: :user, id: grantee.id, permission: "manage_private_spaces" }] }

      before do
        Category.stubs(:mandatory_acl).returns(
          [{ type: :user, id: grantee.id, permission: "moderate" }],
        )
      end

      it { is_expected.to fail_a_contract }
    end

    context "when a user and a group share an id" do
      let(:acl_entries) do
        [
          { type: :user, id: grantee.id, permission: "moderate" },
          { type: :group, id: grantee.id, permission: "manage_private_spaces" },
        ]
      end

      it "is not treated as a duplicate" do
        expect(result).not_to fail_a_contract
      end
    end

    context "when a replacement is invalid" do
      it "leaves the previous assignment unchanged" do
        described_class.call(params:, guardian: admin.guardian)
        before_state =
          AccessControlList
            .where(target: category)
            .order(:id)
            .pluck(:permission, :allowed_user_ids, :allowed_group_ids)

        bad = [
          { type: :user, id: grantee.id, permission: "moderate" },
          { type: :user, id: grantee.id, permission: "manage_private_spaces" },
        ]
        described_class.call(params: params.merge(acl_entries: bad), guardian: admin.guardian)

        expect(
          AccessControlList
            .where(target: category)
            .order(:id)
            .pluck(:permission, :allowed_user_ids, :allowed_group_ids),
        ).to eq(before_state)
      end
    end

    context "when entries try to grant ownership" do
      let(:acl_entries) { [{ type: :user, id: grantee.id, permission: "owner" }] }

      it "is rejected by the ACL service without writing" do
        expect(result).to fail_a_step(:apply_acl)
        expect(AccessControlList.where(target: category)).to be_empty
      end
    end

    context "when entries use a permission the category does not define" do
      let(:acl_entries) { [{ type: :group, id: group.id, permission: "edit" }] }

      it "is rejected by the ACL service without writing" do
        expect(result).to fail_a_step(:apply_acl)
        expect(AccessControlList.where(target: category)).to be_empty
      end
    end

    context "when entries grant moderation to a non-staff automatic group" do
      let(:acl_entries) do
        [{ type: :group, id: Group::AUTO_GROUPS[:trust_level_0], permission: "moderate" }]
      end

      it "is rejected by the ACL service without writing" do
        expect(result).to fail_a_step(:apply_acl)
        expect(AccessControlList.where(target: category)).to be_empty
      end
    end

    context "when entries grant moderation to a staff automatic group" do
      let(:acl_entries) do
        [{ type: :group, id: Group::AUTO_GROUPS[:moderators], permission: "moderate" }]
      end

      it { is_expected.to run_successfully }
    end
  end
end
