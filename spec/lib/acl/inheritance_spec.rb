# frozen_string_literal: true

RSpec.describe Acl::Inheritance do
  class InheritanceSpecNode < ActiveRecord::Base
    include AclTarget

    self.table_name = "posts"
    ACL_PERMISSIONS = Acl::Permissions.new(:view, :edit)
  end

  class InheritanceSpecParents
    PERMISSIONS = { "view" => "view", "edit" => "edit" }.freeze

    def self.child_model = InheritanceSpecNode

    def self.parent_model = InheritanceSpecNode

    def self.parent_pairs
      child_model.unscoped.joins(<<~SQL).select("posts.id AS child_id, parents.id AS parent_id")
        INNER JOIN posts AS parents
          ON parents.topic_id = posts.topic_id AND parents.post_number = posts.reply_to_post_number
      SQL
    end
  end

  fab!(:member, :user)
  fab!(:other_member, :user)
  fab!(:readers, :group)
  fab!(:editors, :group)
  fab!(:root_post, :post)
  fab!(:child_post) do
    Fabricate(:post, topic: root_post.topic, reply_to_post_number: root_post.post_number)
  end

  let(:root) { root_post.becomes(InheritanceSpecNode) }
  let(:child) { child_post.becomes(InheritanceSpecNode) }
  let(:plugin) { Struct.new(:enabled?).new(true) }

  before do
    DiscoursePluginRegistry.register_acl_parent_provider(InheritanceSpecParents, plugin)
    readers.add(member)
    readers.add(other_member)
    grant(root, "view", readers)
    AccessControlPolicy.set_propagation!(root, true)
  end

  after { DiscoursePluginRegistry.reset_register!(:acl_parent_providers) }

  def grant(target, permission, *grantees)
    AccessControlList.bulk_insert_flattened_acl!(
      grantees.map { |grantee| AccessControlList.flat_acl_for(grantee, permission) },
      target,
      "core",
    )
  end

  it "resolves local user overrides in point and list lookups and restores inheritance on removal" do
    grant(child, "edit", member)

    expect(member.guardian.has_acl_permission?(child, "view")).to eq(false)
    expect(member.guardian.has_acl_permission?(child, "edit")).to eq(true)
    expect(other_member.guardian.has_acl_permission?(child, "view")).to eq(true)
    expect(
      member.guardian.target_ids_with_acl_permission(InheritanceSpecNode, "view"),
    ).to contain_exactly(root.id)
    expect(
      InheritanceSpecNode.with_acl_permission(other_member.guardian, "view").ids,
    ).to contain_exactly(root.id, child.id)

    AccessControlList.where(target: child).delete_all

    expect(member.guardian.has_acl_permission?(child, "view")).to eq(true)
  end

  it "preserves same-level group grants and applies local assignments for users without inherited access" do
    editors.add(member)
    outsider = Fabricate(:user)
    grant(child, "edit", member, outsider)
    grant(child, "view", editors)

    guardian = member.reload.guardian
    guardian.preload_inherited_acl_permissions(InheritanceSpecNode, [child.id, root.id, child.id])

    expect(guardian.has_acl_permission?(child, "edit")).to eq(true)
    expect(guardian.has_acl_permission?(child, "view")).to eq(true)
    expect(outsider.guardian.has_acl_permission?(root, "edit")).to eq(false)
    expect(outsider.guardian.has_acl_permission?(child, "edit")).to eq(true)
    expect(other_member.guardian.has_acl_permission?(child, "view")).to eq(true)
  end

  it "overrides an inherited direct grant with a local direct grant" do
    grant(root, "edit", member)
    grant(child, "view", member)

    expect(member.guardian.has_acl_permission?(child, "edit")).to eq(false)
    expect(member.guardian.has_acl_permission?(child, "view")).to eq(true)
  end

  it "passes through a parent whose checkbox is off and follows relationship changes" do
    grandchild_post =
      Fabricate(:post, topic: child_post.topic, reply_to_post_number: child_post.post_number)
    grandchild = grandchild_post.becomes(InheritanceSpecNode)
    grant(child, "edit", member)

    expect(member.guardian.has_acl_permission?(grandchild, "view")).to eq(true)
    expect(
      InheritanceSpecNode.where(id: grandchild.id).with_acl_permission(member.guardian, "view"),
    ).to contain_exactly(grandchild)

    AccessControlPolicy.set_propagation!(child, true)

    expect(member.guardian.has_acl_permission?(grandchild, "view")).to eq(false)
    expect(member.guardian.has_acl_permission?(grandchild, "edit")).to eq(true)

    grandchild.update!(reply_to_post_number: nil)

    expect(member.guardian.has_acl_permission?(grandchild, "edit")).to eq(false)
  end

  it "scopes eligible targets before applying a listing limit" do
    other = Fabricate(:post).becomes(InheritanceSpecNode)
    scope = InheritanceSpecNode.where(id: [child.id, other.id]).order(id: :desc).limit(1)

    expect(scope.with_any_acl_permissions(member.guardian, %w[view edit])).to contain_exactly(child)
  end

  it "keeps ownership explicit and previews the inherited access a departing owner would retain" do
    grant(root, "owner", member)
    grant(child, "owner", other_member)

    expect(member.guardian.is_acl_owner?(root)).to eq(true)
    expect(member.guardian.is_acl_owner?(child)).to eq(false)
    expect(member.guardian.has_acl_permission?(child, "edit")).to eq(false)

    preview =
      AccessControlList::EvaluateModification.call(
        guardian: other_member.guardian,
        params: {
          target_type: InheritanceSpecNode.name,
          target_id: child.id,
          new_acl: [],
        },
      )

    expect(preview).to run_successfully
  end

  it "applies the checked target's mandatory and banned grantee combinations" do
    InheritanceSpecNode.stubs(:mandatory_acl).returns(
      [{ type: :group, id: editors.id, permission: "edit" }],
    )
    InheritanceSpecNode.stubs(:banned_acl).returns(
      [{ type: :group, id: readers.id, permission: "view" }],
    )
    editors.add(member)

    expect(member.reload.guardian.has_acl_permission?(child, "edit")).to eq(true)
    expect(member.guardian.has_acl_permission?(child, "view")).to eq(false)
  end

  it "saves propagation with the ACL and removes the policy when disabled" do
    admin = Fabricate(:admin)
    params = {
      acl_target_type: InheritanceSpecNode.name,
      acl_target_id: child.id,
      acl_entries: [],
      initial_owner_user_id: admin.id,
      source: "core",
    }

    expect(
      AccessControlList::Apply.call(
        guardian: admin.guardian,
        params: params.merge(apply_to_children: true),
      ),
    ).to run_successfully
    expect(AccessControlPolicy.applies_to_children?(child)).to eq(true)
    expect(admin.guardian.is_acl_owner?(child)).to eq(true)

    expect(
      AccessControlList::Apply.call(
        guardian: admin.guardian,
        params: params.merge(apply_to_children: false),
      ),
    ).to run_successfully
    expect(AccessControlPolicy.where(target: child)).to be_empty
  end

  context "with a cross-type provider" do
    class InheritanceSpecChannel < ActiveRecord::Base
      include AclTarget

      self.table_name = "posts"
      ACL_PERMISSIONS = Acl::Permissions.new(:post)
    end

    class InheritanceSpecChannelParents < InheritanceSpecParents
      PERMISSIONS = { "post" => "view" }.freeze

      def self.child_model = InheritanceSpecChannel

      def self.parent_pairs
        super.where(post_type: Post.types[:small_action])
      end
    end

    before do
      DiscoursePluginRegistry.register_acl_parent_provider(InheritanceSpecChannelParents, plugin)
    end

    it "maps a dedicated child's permission while a shared link keeps its own audience" do
      shared =
        Fabricate(
          :post,
          topic: child_post.topic,
          reply_to_post_number: child_post.post_number,
        ).becomes(InheritanceSpecChannel)
      dedicated =
        Fabricate(
          :post,
          topic: child_post.topic,
          reply_to_post_number: child_post.post_number,
          post_type: Post.types[:small_action],
        ).becomes(InheritanceSpecChannel)

      expect(member.guardian.has_acl_permission?(shared, "post")).to eq(false)
      expect(member.guardian.has_acl_permission?(dedicated, "post")).to eq(true)
      expect(
        member.guardian.target_ids_with_acl_permission(InheritanceSpecChannel, "post"),
      ).to contain_exactly(dedicated.id)

      grant(child, "edit", member)
      AccessControlPolicy.set_propagation!(child, true)

      expect(member.guardian.has_acl_permission?(dedicated, "post")).to eq(false)
    end

    it "requires one parent across enabled providers" do
      second_provider = Class.new(InheritanceSpecChannelParents)
      parent_id = root.id
      second_provider.define_singleton_method(:parent_pairs) do
        super().reselect("posts.id AS child_id, #{parent_id} AS parent_id")
      end
      second_plugin = Struct.new(:enabled?).new(true)
      DiscoursePluginRegistry.register_acl_parent_provider(second_provider, second_plugin)
      dedicated =
        Fabricate(
          :post,
          topic: child_post.topic,
          reply_to_post_number: child_post.post_number,
          post_type: Post.types[:small_action],
        ).becomes(InheritanceSpecChannel)

      expect(member.guardian.has_acl_permission?(dedicated, "post")).to eq(false)

      second_plugin[0] = false

      expect(member.guardian.has_acl_permission?(dedicated, "post")).to eq(true)
    end
  end
end
