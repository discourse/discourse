# frozen_string_literal: true

RSpec.describe AccessControlList::Apply do
  class ApplyAclTargetSpecTarget < ActiveRecord::Base
    include AclTarget

    self.table_name = "categories"

    def self.name
      "ApplyAclTargetSpecTarget"
    end

    ACL_PERMISSIONS = Acl::Permissions.new(:view, :edit, :manage)
  end

  class ApplyAclTargetSpecParents
    PERMISSIONS = { "view" => "view", "edit" => "edit", "manage" => "manage" }.freeze

    def self.child_model = ApplyAclTargetSpecTarget

    def self.parent_model = ApplyAclTargetSpecTarget

    def self.parent_pairs
      child_model
        .where.not(parent_category_id: nil)
        .select("categories.id AS child_id, categories.parent_category_id AS parent_id")
    end
  end

  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:acl_target_type) }
    it { is_expected.to allow_value(1).for(:acl_target_id) }
    it { is_expected.not_to allow_value(0).for(:acl_target_id) }
    it { is_expected.to validate_presence_of(:source) }
    it { is_expected.to validate_length_of(:source).is_at_most(100) }
    it { is_expected.to allow_value([Discourse::SYSTEM_USER_ID]).for(:owner_user_ids) }
    it { is_expected.not_to allow_value([0]).for(:owner_user_ids) }
    it { is_expected.not_to allow_value([-2]).for(:owner_user_ids) }

    it "bounds permission entries" do
      stub_const(AccessControlList, :MAX_ENTRIES, 2) do
        entries = Array.new(2) { { type: :group, id: 1, permission: "view" } }
        contract = described_class.new(acl_entries: entries)
        contract.validate
        expect(contract.errors[:acl_entries]).to be_empty

        contract.acl_entries = entries + [entries.first]
        contract.validate
        expect(contract.errors[:acl_entries]).to be_present
      end
    end

    it "bounds owners" do
      stub_const(AccessControlList, :MAX_OWNERS, 1) do
        contract = described_class.new(owner_user_ids: [1])
        contract.validate
        expect(contract.errors[:owner_user_ids]).to be_empty

        contract.owner_user_ids = [1, 2]
        contract.validate
        expect(contract.errors[:owner_user_ids]).to be_present
      end
    end

    it "rejects conflicting propagation flags for the same grant" do
      grant = { type: :group, id: 1, permission: "view" }
      contract =
        described_class.new(
          acl_target_type: ApplyAclTargetSpecTarget.name,
          acl_target_id: 1,
          acl_entries: [
            grant.merge(apply_to_children: true),
            grant.merge(apply_to_children: false),
          ],
          source: "test_source",
        )

      expect(contract).not_to be_valid
    end

    it "rejects ACL entries supplied as an object" do
      contract =
        described_class.new(
          acl_target_type: ApplyAclTargetSpecTarget.name,
          acl_target_id: 1,
          acl_entries: {
            type: :group,
            id: 1,
            permission: "view",
            apply_to_children: true,
          },
          source: "test_source",
        )

      expect(contract).not_to be_valid
      expect(contract.errors[:acl_entries]).to be_present
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:admin)
    fab!(:target_owner, :user)
    fab!(:co_owner, :user)
    fab!(:other_user, :user)
    fab!(:group)
    fab!(:other_group, :group)
    fab!(:target) { Fabricate(:category).becomes(ApplyAclTargetSpecTarget) }

    let(:params) do
      {
        acl_target_type: target.class.name,
        acl_target_id: target.id,
        acl_entries:,
        source: "test_source",
        initial_owner_user_id: target_owner.id,
        owner_user_ids:,
      }
    end
    let(:dependencies) { { guardian: admin.guardian } }
    let(:acl_entries) do
      [
        { type: :group, id: group.id, permission: "view" },
        { type: :group, id: other_group.id, permission: "edit" },
      ]
    end
    let(:owner_user_ids) { nil }

    context "when the contract is invalid" do
      let(:params) { super().merge(acl_target_id: 0) }

      it { is_expected.to fail_a_contract }
    end

    context "when the ACL target is not found" do
      let(:params) { super().merge(acl_target_id: 999_999) }

      it { is_expected.to fail_to_find_a_model(:acl_target) }
    end

    context "when an owner is submitted as an ordinary ACL entry" do
      let(:acl_entries) do
        [{ type: :user, id: target_owner.id, permission: Acl::Permissions::OWNER }]
      end

      it { is_expected.to fail_a_policy(:has_no_owner_entries) }
    end

    context "when an ordinary ACL grantee does not exist" do
      let(:acl_entries) { [{ type: :user, id: 999_999, permission: "view" }] }

      it { is_expected.to fail_a_policy(:grantees_exist) }
    end

    context "when the actor cannot see a requested group" do
      fab!(:hidden_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }

      let(:dependencies) { { guardian: target_owner.guardian } }
      let(:acl_entries) { [{ type: :group, id: hidden_group.id, permission: "view" }] }

      it "rejects adding the group" do
        expect(result).to fail_a_policy(:can_see_added_groups)
      end

      it "keeps the group when it already has access" do
        Fabricate(
          :access_control_list_with_groups,
          target:,
          permission: "view",
          groups: [hidden_group],
        )

        expect(result).to run_successfully
        expect(AccessControlList.find_by!(target:, permission: "view").allowed_group_ids).to eq(
          [hidden_group.id],
        )
      end
    end

    context "when a requested owner does not exist" do
      let(:owner_user_ids) { [co_owner.id, 999_999] }

      it { is_expected.to fail_a_policy(:requested_owners_exist) }
    end

    context "when propagation is requested for a target without a parent provider" do
      let(:acl_entries) do
        [{ type: :group, id: group.id, permission: "view", apply_to_children: true }]
      end

      it { is_expected.to fail_a_policy(:can_configure_propagation) }
    end

    context "when the target can propagate grants" do
      before do
        DiscoursePluginRegistry.register_acl_parent_provider(
          ApplyAclTargetSpecParents,
          Struct.new(:enabled?).new(true),
        )
      end

      after { DiscoursePluginRegistry.reset_register!(:acl_parent_providers) }

      context "with local and propagating assignments for the same role" do
        let(:acl_entries) do
          [
            { type: :group, id: group.id, permission: "view", apply_to_children: false },
            { type: :group, id: other_group.id, permission: "view", apply_to_children: true },
            { type: :user, id: other_user.id, permission: "view", apply_to_children: true },
          ]
        end

        it "stores one role and propagates only the selected grants" do
          expect(result).to run_successfully

          view_acl = AccessControlList.where(target:, permission: "view").sole
          expect(view_acl.allowed_group_ids).to contain_exactly(group.id, other_group.id)
          expect(view_acl.allowed_user_ids).to eq([other_user.id])
          expect(
            AccessControlListPropagation.where(access_control_list: view_acl).pluck(
              :grantee_type,
              :grantee_id,
            ),
          ).to contain_exactly(["group", other_group.id], ["user", other_user.id])
        end
      end

      context "with an existing propagating assignment" do
        fab!(:owner_acl) do
          Fabricate(
            :access_control_list_with_users,
            target:,
            permission: Acl::Permissions::OWNER,
            users: [target_owner],
          )
        end
        fab!(:view_acl) do
          Fabricate(:access_control_list_with_groups, target:, permission: "view", groups: [group])
        end

        before do
          AccessControlListPropagation.create!(
            access_control_list: view_acl,
            grantee_type: "group",
            grantee_id: group.id,
          )
        end

        it "makes an existing propagating grant local when the request omits the flag" do
          expect(result).to run_successfully

          replacement = AccessControlList.where(target:, permission: "view").sole
          expect(replacement.allowed_group_ids).to eq([group.id])
          expect(AccessControlListPropagation.where(access_control_list: replacement)).to be_empty
        end

        context "when the request turns propagation off" do
          let(:acl_entries) do
            [{ type: :group, id: group.id, permission: "view", apply_to_children: false }]
          end

          it "keeps the local role and audits the scope change" do
            history =
              UserHistory.where(
                action: UserHistory.actions[:change_access_control_list_permissions],
                subject: "#{target.class.polymorphic_name} (#{target.id})",
              )

            expect { result }.to change { history.count }.by(1)
            expect(result).to run_successfully

            replacement = AccessControlList.where(target:, permission: "view").sole
            expect(replacement.allowed_group_ids).to eq([group.id])
            expect(AccessControlListPropagation.where(access_control_list: replacement)).to be_empty
            expect(history.sole.previous_value).to include("propagating_group_ids: #{group.id}")
            expect(history.sole.new_value).not_to include("propagating_group_ids: #{group.id}")
          end
        end
      end

      context "when propagation is requested for a mandatory grant" do
        let(:mandatory_grant) { { type: :group, id: group.id, permission: "view" } }
        let(:acl_entries) { [mandatory_grant.merge(apply_to_children: true)] }

        before { ApplyAclTargetSpecTarget.stubs(:mandatory_acl).returns([mandatory_grant]) }

        it "keeps the mandatory grant local" do
          expect(result).to run_successfully

          view_acl = AccessControlList.where(target:, permission: "view").sole
          expect(view_acl.allowed_group_ids).to eq([group.id])
          expect(AccessControlListPropagation.where(access_control_list: view_acl)).to be_empty
        end
      end
    end

    context "when the system user is the current and requested owner" do
      fab!(:owner_acl) do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [Discourse.system_user],
        )
      end

      let(:acl_entries) { [] }
      let(:owner_user_ids) { [Discourse::SYSTEM_USER_ID] }

      it "preserves the system user as the owner" do
        expect(result).to run_successfully
        expect(
          AccessControlList.find_by!(target:, permission: Acl::Permissions::OWNER).allowed_user_ids,
        ).to eq([Discourse::SYSTEM_USER_ID])
      end
    end

    context "without an initial owner for an ownerless target" do
      let(:params) { super().merge(initial_owner_user_id: 999_999) }

      it { is_expected.to fail_a_policy(:has_initial_owner) }
    end

    context "when a non-owner requests an ownership change" do
      fab!(:owner_acl) do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [target_owner],
        )
      end

      let(:dependencies) { { guardian: other_user.guardian } }
      let(:owner_user_ids) { [target_owner.id, co_owner.id] }

      it { is_expected.to fail_a_policy(:can_change_owners) }
    end

    context "when an owner removes the final owner" do
      fab!(:owner_acl) do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [target_owner],
        )
      end

      let(:dependencies) { { guardian: target_owner.guardian } }
      let(:owner_user_ids) { [] }

      it { is_expected.to fail_a_policy(:has_at_least_one_owner) }
    end

    context "when an unknown permission is requested" do
      let(:acl_entries) { [{ type: :group, id: group.id, permission: "unknown" }] }

      it { is_expected.to fail_a_policy(:has_valid_permissions) }
    end

    context "when a banned ACL entry is requested" do
      let(:acl_entries) { [{ type: :group, id: group.id, permission: "edit" }] }

      before do
        ApplyAclTargetSpecTarget.stubs(:banned_acl).returns(
          [{ type: :group, id: group.id, permission: "edit" }],
        )
      end

      it { is_expected.to fail_a_policy(:has_no_banned_acl) }
    end

    context "with mandatory permissions and a bounded final ACL" do
      before do
        ApplyAclTargetSpecTarget.stubs(:mandatory_acl).returns(
          [{ type: :group, id: Group::AUTO_GROUPS[:admins], permission: "manage" }],
        )
      end

      it "rejects mandatory permissions that push the replacement over the limit without persisting" do
        stub_const(AccessControlList, :MAX_ENTRIES, 2) do
          expect { result }.not_to change { AccessControlList.where(target:).count }
          expect(result).to fail_a_policy(:has_bounded_acl_entries)
        end
      end

      it "roundtrips the final maximum including mandatory permissions through an owner-only update" do
        stub_const(AccessControlList, :MAX_ENTRIES, 2) do
          initial_result =
            described_class.call(
              params: params.merge(acl_entries: [acl_entries.first]),
              **dependencies,
            )
          expect(initial_result).to run_successfully

          stored_entries =
            AccessControlList
              .where(target:)
              .flattened_list(for_target: target)
              .reject { |entry| entry[:permission] == Acl::Permissions::OWNER }
          expect(
            stored_entries.map { |entry| entry.slice(:type, :id, :permission) },
          ).to contain_exactly(
            acl_entries.first,
            { type: :group, id: Group::AUTO_GROUPS[:admins], permission: "manage" },
          )

          owner_result =
            described_class.call(
              params:
                params.merge(
                  acl_entries: stored_entries,
                  owner_user_ids: [target_owner.id, co_owner.id],
                ),
              **dependencies,
            )
          expect(owner_result).to run_successfully
          expect(
            AccessControlList
              .where(target:)
              .flattened_list(for_target: target)
              .reject { |entry| entry[:permission] == Acl::Permissions::OWNER },
          ).to contain_exactly(*stored_entries)
          expect(
            AccessControlList.find_by!(
              target:,
              permission: Acl::Permissions::OWNER,
            ).allowed_user_ids,
          ).to contain_exactly(target_owner.id, co_owner.id)
        end
      end
    end

    it "rejects an implicit creator plus a requested co-owner over the final owner limit" do
      stub_const(AccessControlList, :MAX_OWNERS, 1) do
        bounded_result = nil
        expect {
          bounded_result =
            described_class.call(
              params: params.merge(owner_user_ids: [co_owner.id]),
              **dependencies,
            )
        }.not_to change { AccessControlList.where(target:).count }
        expect(bounded_result).to fail_a_policy(:has_bounded_owners)
      end
    end

    it "accepts the creator already requested at the final owner limit" do
      stub_const(AccessControlList, :MAX_OWNERS, 1) do
        bounded_result =
          described_class.call(
            params: params.merge(owner_user_ids: [target_owner.id]),
            **dependencies,
          )

        expect(bounded_result).to run_successfully
        expect(
          AccessControlList.find_by!(target:, permission: Acl::Permissions::OWNER).allowed_user_ids,
        ).to eq([target_owner.id])
      end
    end

    context "when applying an initial ACL" do
      it { is_expected.to run_successfully }

      it "persists the owner and ordinary permissions with the source" do
        expect { result }.to change { AccessControlList.where(target:).count }.from(0).to(3)

        expect(AccessControlList.where(target:).pluck(:source).uniq).to eq(["test_source"])
        expect(AccessControlList.find_by!(target:, permission: "view").allowed_group_ids).to eq(
          [group.id],
        )
        expect(AccessControlList.find_by!(target:, permission: "edit").allowed_group_ids).to eq(
          [other_group.id],
        )
        expect(
          AccessControlList.find_by!(target:, permission: Acl::Permissions::OWNER).allowed_user_ids,
        ).to eq([target_owner.id])
      end

      it "logs the ordinary permission and owner changes" do
        expect { result }.to change {
          UserHistory.where(
            action: UserHistory.actions[:change_access_control_list_permissions],
          ).count
        }.by(1).and change {
                UserHistory.where(action: UserHistory.actions[:add_access_control_list_owner]).count
              }.by(1)
      end
    end

    context "when a deleted owner is submitted after their ownership was transferred" do
      fab!(:owner_acl) do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [target_owner],
        )
      end

      let(:owner_user_ids) { [target_owner.id] }

      before { target_owner.destroy! }

      it "rejects the stale owner and preserves the replacement admin" do
        expect(result).to fail_a_policy(:requested_owners_exist)
        expect(owner_acl.reload.allowed_user_ids).to eq([admin.id])
      end
    end

    context "when an admin specifies owners for an ownerless target" do
      let(:acl_entries) { [] }
      let(:owner_user_ids) { [co_owner.id] }

      it "retains the initial owner and adds every requested owner" do
        expect(result).to run_successfully
        expect(
          AccessControlList.find_by!(target:, permission: Acl::Permissions::OWNER).allowed_user_ids,
        ).to contain_exactly(target_owner.id, co_owner.id)
      end
    end

    context "when existing owners are omitted from the request" do
      fab!(:owner_acl) do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [target_owner],
        )
      end

      it "preserves the current owners" do
        expect(result).to run_successfully
        expect(
          AccessControlList.find_by!(target:, permission: Acl::Permissions::OWNER).allowed_user_ids,
        ).to eq([target_owner.id])
      end
    end

    context "when a current owner replaces the owner set" do
      fab!(:owner_acl) do
        Fabricate(
          :access_control_list_with_users,
          target:,
          permission: Acl::Permissions::OWNER,
          users: [target_owner, co_owner],
        )
      end

      let(:dependencies) { { guardian: target_owner.guardian } }
      let(:acl_entries) { [] }
      let(:owner_user_ids) { [co_owner.id] }

      it "allows self-removal while another owner remains" do
        expect(result).to run_successfully
        expect(
          AccessControlList.find_by!(target:, permission: Acl::Permissions::OWNER).allowed_user_ids,
        ).to eq([co_owner.id])
      end

      it "logs the ownership removal without an ordinary permission change" do
        expect { result }.to change {
          UserHistory.where(action: UserHistory.actions[:remove_access_control_list_owner]).count
        }.by(1).and not_change {
                UserHistory.where(
                  action: UserHistory.actions[:change_access_control_list_permissions],
                ).count
              }

        expect(UserHistory.last).to have_attributes(
          subject: "#{target.class.name} (#{target.id})",
          target_user_id: target_owner.id,
        )
      end
    end

    context "when the target pins ownership to specific users" do
      before do
        ApplyAclTargetSpecTarget.stubs(:exclusive_acl_owner_user_ids).returns(
          [Discourse::SYSTEM_USER_ID],
        )
      end

      context "when seeding an initial owner outside the permitted set" do
        it { is_expected.to fail_a_policy(:owners_are_permitted) }
      end

      context "when seeding a permitted initial owner" do
        let(:params) { super().merge(initial_owner_user_id: Discourse::SYSTEM_USER_ID) }

        it { is_expected.to run_successfully }
      end

      context "when an admin requests a different owner set" do
        let(:owner_user_ids) { [co_owner.id] }

        it { is_expected.to fail_a_policy(:owners_are_permitted) }
      end

      context "when the existing owners are kept" do
        let(:params) { super().merge(initial_owner_user_id: Discourse::SYSTEM_USER_ID) }

        before { described_class.call(params:, guardian: admin.guardian) }

        it "keeps the permitted owner when the ACL is replaced" do
          expect(
            described_class.call(params: params.merge(acl_entries: []), guardian: admin.guardian),
          ).to run_successfully
          expect(target.reload.permission_acl.permission_user_ids(Acl::Permissions::OWNER)).to eq(
            [Discourse::SYSTEM_USER_ID],
          )
        end
      end
    end
  end
end
