# frozen_string_literal: true

RSpec.describe Categories::UpdateManagedCategory do
  describe "concurrent permission changes" do
    # The two saves need separate connections that can see each other's commits.
    self.use_transactional_tests = false

    let!(:admin) { Fabricate(:admin) }
    let!(:manager) { Fabricate(:user) }
    let!(:visible_group) { Fabricate(:group) }
    let!(:hidden_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }
    let!(:category) { Fabricate(:category) }
    let!(:grant) do
      Fabricate(
        :access_control_list_with_users,
        target: category,
        permission: Category::ACL_PERMISSIONS.manage_private_spaces,
        users: [manager],
      )
    end

    let(:full) { CategoryGroup.permission_types[:full] }
    let(:create_post) { CategoryGroup.permission_types[:create_post] }
    let(:readonly) { CategoryGroup.permission_types[:readonly] }

    before do
      SiteSetting.enable_category_moderation_acl = true
      category.set_permissions(visible_group.id => full, hidden_group.id => readonly)
      category.save!
    end

    after do
      UserHistory.where(category_id: category.id).delete_all
      grant.destroy!
      category.reload.destroy!
      [visible_group, hidden_group, manager, admin, category.user].each(&:destroy!)
    end

    def save_as_manager(permissions)
      described_class.call(
        guardian: User.find(manager.id).guardian,
        params: {
          category_id: category.id,
        },
        attributes: {
        },
        submitted_keys: [:permissions],
        requested_permissions: permissions.transform_keys(&:name),
      )
    end

    def save_as_admin(permissions)
      attributes = { permissions: permissions.transform_keys(&:name) }
      Categories::UpdateCategory.call(
        guardian: User.find(admin.id).guardian,
        params: {
          category_id: category.id,
        },
        category: Category.find(category.id),
        attributes:,
        log_attributes: attributes.dup,
      )
    end

    # Runs `first` and keeps its transaction open until `second` is blocked by it.
    def overlap(first:, second:)
      backend_pid = Queue.new
      waiting_save = nil

      Category.transaction do
        expect(first.call).to run_successfully

        waiting_save =
          Thread.new do
            Category.with_connection do |connection|
              backend_pid << connection.select_value("SELECT pg_backend_pid()")
              second.call
            end
          end

        pid = backend_pid.pop(timeout: 5)
        Timeout.timeout(5) do
          sleep(0.01) until DB.query_single("SELECT unnest(pg_blocking_pids(:pid))", pid:).any?
        end
      end

      expect(waiting_save.join(5)).to eq(waiting_save)
      waiting_save.value
    ensure
      waiting_save&.kill&.join if waiting_save&.alive?
    end

    def saved_permissions
      CategoryGroup.where(category_id: category.id).pluck(:group_id, :permission_type)
    end

    it "does not restore a hidden group an admin is removing" do
      result =
        overlap(
          first: -> { save_as_admin(visible_group => full) },
          second: -> { save_as_manager(visible_group => create_post) },
        )

      expect(result).to run_successfully
      expect(saved_permissions).to contain_exactly([visible_group.id, create_post])
    end

    it "keeps the level an admin is giving a hidden group" do
      result =
        overlap(
          first: -> { save_as_admin(visible_group => full, hidden_group => full) },
          second: -> { save_as_manager(visible_group => create_post) },
        )

      expect(result).to run_successfully
      expect(saved_permissions).to contain_exactly(
        [visible_group.id, create_post],
        [hidden_group.id, full],
      )
    end

    it "keeps a hidden group an admin is adding" do
      category.set_permissions(visible_group.id => full)
      category.save!

      result =
        overlap(
          first: -> { save_as_admin(visible_group => full, hidden_group => readonly) },
          second: -> { save_as_manager(visible_group => create_post) },
        )

      expect(result).to run_successfully
      expect(saved_permissions).to contain_exactly(
        [visible_group.id, create_post],
        [hidden_group.id, readonly],
      )
    end

    it "replaces the manager's permissions when the admin saves last" do
      result =
        overlap(
          first: -> { save_as_manager(visible_group => create_post) },
          second: -> { save_as_admin(visible_group => readonly, hidden_group => full) },
        )

      expect(result).to run_successfully
      expect(saved_permissions).to contain_exactly(
        [visible_group.id, readonly],
        [hidden_group.id, full],
      )
    end
  end
end
