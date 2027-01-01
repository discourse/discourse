# frozen_string_literal: true

RSpec.describe Category::CreateRestrictedChild do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:parent_category_id) }
    it { is_expected.to validate_presence_of(:name) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, guardian:) }

    fab!(:user)
    fab!(:other_user, :user)
    fab!(:parent, :category)
    fab!(:outside, :category)

    let(:guardian) { Guardian.new(user.reload) }
    let(:parent_category_id) { parent.id }
    let(:params) { { parent_category_id:, name: "Delegated space", description: "Hello" } }

    before do
      SiteSetting.enable_category_moderation_acl = true
      SiteSetting.max_category_nesting = 3
    end

    def grant(category, permission, opt_in: true, user: self.user)
      AccessControlList::Apply.call(
        guardian: Fabricate(:admin).guardian,
        params: {
          acl_target_type: "Category",
          acl_target_id: category.id,
          acl_entries: [{ type: :user, id: user.id, permission:, apply_to_children: opt_in }],
          source: "core",
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      )
    end

    context "with a cascading manage grant on the parent" do
      before { grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces) }

      it "treats a blank access group as omitted" do
        [nil, ""].each_with_index do |blank, i|
          params[:access_group_id] = blank
          params[:name] = "Blank group #{i}"
          expect(described_class.call(params:, guardian:)).to run_successfully
        end
      end

      it "creates a restricted child with no ordinary members" do
        expect { expect(result).to run_successfully }.to change { Category.count }.by(
          1,
        ).and change { UserHistory.where(action: UserHistory.actions[:create_category]).count }.by(
                1,
              )

        child = result.category.reload
        expect(child).to have_attributes(
          name: "Delegated space",
          parent_category_id: parent.id,
          read_restricted: true,
          user_id: user.id,
        )
        expect(child.category_groups).to be_empty
        expect(parent.reload.category_groups).to be_empty
        expect(Guardian.new(user.reload).can_see_category?(child)).to eq(true)
        expect(Guardian.new(other_user).can_see_category?(child)).to eq(false)
      end

      it "does not create groups" do
        expect { result }.not_to change { Group.count }
      end

      it "fails on invalid names without creating anything" do
        params[:name] = "a" * 100
        expect { expect(result).to fail_a_step(:create_category) }.not_to change { Category.count }
      end

      it "fails when the nesting depth would be exceeded" do
        SiteSetting.max_category_nesting = 2
        deep = Fabricate(:category, parent_category: parent)
        grant(deep, Category::ACL_PERMISSIONS.manage_private_spaces, opt_in: false)
        params[:parent_category_id] = deep.id

        expect { expect(result).to fail_a_step(:create_category) }.not_to change { Category.count }
      end

      it "fails for an overlong description" do
        params[:description] = "a" * (CategoryCreator::MAX_DESCRIPTION_LENGTH + 1)

        expect { expect(result).to fail_a_contract }.not_to change { Category.count }
      end

      it "creates a child for the manager without granting the parent's group access" do
        group = Fabricate(:group)
        group.add(other_user)
        parent.update!(permissions: { group => :full })

        expect(result).to run_successfully
        child = result.category.reload
        expect(child).to be_read_restricted
        expect(child.category_groups).to be_empty
        expect(user.reload.guardian.can_manage_category_private_space?(child)).to eq(true)
        expect(other_user.guardian.can_see_category?(parent)).to eq(true)
        expect(other_user.guardian.can_see_category?(child)).to eq(false)
      end

      it "creates a restricted child under a parent with an explicit everyone row" do
        parent.update!(permissions: { everyone: :readonly })

        expect(parent.reload).to have_attributes(read_restricted: false)
        expect { expect(result).to run_successfully }.to change { Category.count }.by(1)

        child = result.category.reload
        expect(child).to have_attributes(parent_category_id: parent.id, read_restricted: true)
        expect(child.category_groups).to be_empty
        expect(Guardian.new(user.reload).can_see_category?(child)).to eq(true)
        expect(Guardian.new(other_user).can_see_category?(child)).to eq(false)
      end

      it "creates a child without group grants under a trust level 0 parent" do
        parent.set_permissions(Group::AUTO_GROUPS[:trust_level_0] => :full)
        parent.save!

        expect(result).to run_successfully
        expect(result.category.reload.category_groups).to be_empty
      end

      it "fails when the feature is disabled" do
        SiteSetting.enable_category_moderation_acl = false

        expect(result).to fail_a_policy(:can_manage_parent)
      end

      it "fails for a missing parent" do
        params[:parent_category_id] = 0

        expect(result).to fail_to_find_a_model(:parent_category)
      end
    end

    context "with a selected access group" do
      fab!(:group)
      fab!(:other_group, :group)

      before do
        grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
        parent.set_permissions(group.id => :readonly, other_group.id => :full)
        parent.save!
        params[:access_group_id] = group.id
      end

      it "grants only the chosen group at the parent's level, without copying or membership changes" do
        expect { expect(result).to run_successfully }.to change { Category.count }.by(
          1,
        ).and not_change { GroupUser.count }.and not_change { Group.count }.and not_change {
                            parent.reload.category_groups.pluck(:group_id, :permission_type).sort
                          }

        child = result.category.reload
        expect(child).to have_attributes(read_restricted: true, parent_category_id: parent.id)
        expect(child.category_groups.pluck(:group_id, :permission_type)).to eq(
          [[group.id, CategoryGroup.permission_types[:readonly]]],
        )
        expect(Guardian.new(user.reload).can_see_category?(child)).to eq(true)
        expect(Guardian.new(other_user).can_see_category?(child)).to eq(false)
      end

      it "rejects malformed group ids as an invalid contract without creating anything" do
        ["12abc", "1.9", "0", "-3", " 7", "7 ", "0x10", "99999999999", "1e2", "[1]"].each do |bad|
          params[:access_group_id] = bad
          expect {
            expect(described_class.call(params:, guardian:)).to fail_a_contract
          }.not_to change { Category.count }
        end
      end

      it "accepts a numeric string" do
        params[:access_group_id] = group.id.to_s
        expect(result).to run_successfully
      end

      it "publishes the category only after the outer commit, and never on rollback" do
        order = []
        allow(MessageBus).to receive(:publish).and_wrap_original do |original, channel, *rest|
          order << :publish if channel == "/categories"
          original.call(channel, *rest)
        end

        ActiveRecord::Base.transaction do
          expect(described_class.call(params:, guardian:)).to run_successfully
          order << :before_commit
        end
        expect(order).to eq(%i[before_commit publish])

        order.clear
        params[:name] = "Rolled back space"
        ActiveRecord::Base.transaction do
          described_class.call(params:, guardian:)
          raise ActiveRecord::Rollback
        end
        expect(order).to be_empty
        expect(Category.where(name: "Rolled back space")).to be_empty
      end

      it "denies a group the parent does not grant" do
        params[:access_group_id] = Fabricate(:group).id
        expect { expect(result).to fail_a_policy(:access_group_selectable) }.not_to change {
          Category.count
        }
      end

      it "rejects an unknown group" do
        params[:access_group_id] = Group.maximum(:id) + 100
        expect(result).to fail_a_policy(:access_group_selectable)
      end

      it "rejects everyone and trust level 0" do
        params[:access_group_id] = Group::AUTO_GROUPS[:everyone]
        expect(described_class.call(params:, guardian:)).to fail_a_contract

        params[:access_group_id] = Group::AUTO_GROUPS[:trust_level_0]
        expect(described_class.call(params:, guardian:)).to fail_a_policy(:access_group_selectable)
      end

      it "rejects a group the actor cannot see" do
        group.update!(visibility_level: Group.visibility_levels[:owners])
        expect(result).to fail_a_policy(:access_group_selectable)
      end

      it "rejects a selection under a public parent" do
        parent.set_permissions(everyone: :full)
        parent.save!
        expect { expect(result).to fail_a_policy(:access_group_selectable) }.not_to change {
          Category.count
        }
      end

      it "denies an outsider" do
        expect(described_class.call(params:, guardian: Guardian.new(other_user))).to fail_a_policy(
          :can_manage_parent,
        )
      end
    end

    context "with a parent grant that does not cascade" do
      before { grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces, opt_in: false) }

      it "rolls back the child the actor could not oversee" do
        expect { expect(result).to fail_a_policy(:actor_can_oversee_child) }.to not_change {
          Category.count
        }.and not_change {
                UserHistory.where(action: UserHistory.actions[:create_category]).count
              }.and not_change {
                      Topic.unscoped.where(category_id: parent.id).count
                    }.and not_change { Topic.unscoped.count }.and not_change { Post.unscoped.count }
      end

      it "leaves no definition topic or post for the rolled back child" do
        expect(result).to fail_a_policy(:actor_can_oversee_child)

        expect(Category.where(name: "Delegated space")).to be_empty
        expect(Topic.unscoped.where(title: "About the Delegated space category")).to be_empty
      end
    end

    context "with grants resolved through the shared engine" do
      let(:manage) { Category::ACL_PERMISSIONS.manage_private_spaces }

      it "creates under a descendant that inherits the grant and rolls back nothing" do
        middle = Fabricate(:category, parent_category: parent)
        grant(parent, manage)
        params[:parent_category_id] = middle.id

        expect { expect(result).to run_successfully }.to change { Category.count }.by(1)
        expect(result.category.reload.parent_category_id).to eq(middle.id)
      end

      it "rolls back when a local override on the parent replaces the inherited level" do
        middle = Fabricate(:category, parent_category: parent)
        grant(parent, manage)
        grant(middle, Category::ACL_PERMISSIONS.moderate, opt_in: true)
        params[:parent_category_id] = middle.id

        expect { expect(result).to fail_a_policy(:can_manage_parent) }.not_to change {
          Category.count
        }
      end

      it "keeps the inherited level when a local grant on the parent does not propagate" do
        middle = Fabricate(:category, parent_category: parent)
        grant(parent, manage)
        grant(middle, Category::ACL_PERMISSIONS.moderate, opt_in: false)
        params[:parent_category_id] = middle.id

        expect(result).to fail_a_policy(:can_manage_parent)
      end

      it "creates when a closer grant does not propagate but the inherited one does" do
        middle = Fabricate(:category, parent_category: parent)
        grant(parent, manage)
        grant(middle, manage, opt_in: false)
        params[:parent_category_id] = middle.id

        expect(guardian.can_create_private_subcategory?(middle)).to eq(true)
        expect(result).to run_successfully
      end

      it "rolls back when the child would only inherit moderation" do
        middle = Fabricate(:category, parent_category: parent)
        grant(parent, Category::ACL_PERMISSIONS.moderate)
        grant(middle, manage, opt_in: false)
        params[:parent_category_id] = middle.id

        expect(guardian.can_create_private_subcategory?(middle)).to eq(false)
        expect(result).to fail_a_policy(:actor_can_oversee_child)
      end

      it "denies a parent outside the granted subtree" do
        grant(parent, manage)
        params[:parent_category_id] = outside.id

        expect(result).to fail_a_policy(:can_manage_parent)
      end

      it "denies when inheritance is off for the grant on an ancestor" do
        middle = Fabricate(:category, parent_category: parent)
        grant(parent, manage, opt_in: false)
        params[:parent_category_id] = middle.id

        expect(result).to fail_a_policy(:can_manage_parent)
      end

      it "denies when an ancestor is not reachable" do
        hidden_group = Fabricate(:group)
        hidden = Fabricate(:private_category, group: hidden_group)
        middle = Fabricate(:private_category, group: hidden_group, parent_category: hidden)
        grant(middle, manage)
        params[:parent_category_id] = middle.id

        expect(result).to fail_a_policy(:can_manage_parent)
      end

      it "does not treat staff or the creator as managers" do
        owned = Fabricate(:category, user:)
        params[:parent_category_id] = owned.id

        expect(result).to fail_a_policy(:can_manage_parent)
      end
    end

    it "denies the lower tier even when it cascades" do
      grant(parent, Category::ACL_PERMISSIONS.moderate)

      expect { expect(result).to fail_a_policy(:can_manage_parent) }.not_to change {
        Category.count
      }
    end

    it "denies a category outside the granted scope" do
      grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)
      params[:parent_category_id] = outside.id

      expect(result).to fail_a_policy(:can_manage_parent)
    end

    it "denies an unrelated user and a moderator without a grant" do
      grant(parent, Category::ACL_PERMISSIONS.manage_private_spaces)

      expect(described_class.call(params:, guardian: Guardian.new(other_user))).to fail_a_policy(
        :can_manage_parent,
      )
      expect(
        described_class.call(params:, guardian: Fabricate(:moderator).guardian),
      ).to fail_a_policy(:can_manage_parent)
    end
  end
end
