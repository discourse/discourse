# frozen_string_literal: true

RSpec.describe NestedReplies::TreeLoader do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic) { Fabricate(:topic, user: user) }
  fab!(:op) { Fabricate(:post, topic: topic, user: user, post_number: 1) }

  def create_root(reply_to_post_number: nil, **attributes)
    Fabricate(
      :post,
      topic: topic,
      user: user,
      reply_to_post_number: reply_to_post_number,
      **attributes,
    )
  end

  def create_child(parent, **attributes)
    Fabricate(
      :post,
      topic: topic,
      user: user,
      reply_to_post_number: parent.post_number,
      **attributes,
    )
  end

  def delete_post(post)
    post.update_columns(deleted_at: Time.current)
  end

  describe "#root_posts_scope" do
    it "keeps deleted roots for anonymous and ordinary users only when a live reply remains" do
      deleted_null_leaf = create_root
      deleted_op_leaf = create_root(reply_to_post_number: 1)
      deleted_root_with_live_child = create_root
      deleted_root_with_deleted_child = create_root(reply_to_post_number: 1)
      deleted_root_with_live_grandchild = create_root
      live_root_with_deleted_leaf = create_root
      live_root_with_deleted_parent = create_root(reply_to_post_number: 1)

      create_child(deleted_root_with_live_child)
      deleted_child = create_child(deleted_root_with_deleted_child)
      deleted_middle = create_child(deleted_root_with_live_grandchild)
      create_child(deleted_middle)
      live_deleted_leaf = create_child(live_root_with_deleted_leaf)
      deleted_parent = create_child(live_root_with_deleted_parent)
      deleted_grandchild = create_child(deleted_parent)

      [
        deleted_null_leaf,
        deleted_op_leaf,
        deleted_root_with_live_child,
        deleted_root_with_deleted_child,
        deleted_root_with_live_grandchild,
        deleted_child,
        deleted_middle,
        live_deleted_leaf,
        deleted_parent,
        deleted_grandchild,
      ].each { |post| delete_post(post) }

      stat =
        NestedViewPostStat.create!(
          post: deleted_root_with_live_child,
          direct_reply_count: 0,
          total_descendant_count: 0,
        )
      expect(stat.reload).to have_attributes(direct_reply_count: 0, total_descendant_count: 0)

      expected_ids = [
        deleted_root_with_live_child.id,
        deleted_root_with_live_grandchild.id,
        live_root_with_deleted_leaf.id,
        live_root_with_deleted_parent.id,
      ]

      [Guardian.new, user.guardian].each do |guardian|
        loader = described_class.new(topic: topic, guardian: guardian)
        expect(loader.root_posts_scope("old").pluck(:id)).to eq(expected_ids)
      end
    end

    it "keeps staff root visibility unchanged" do
      deleted_leaf = create_root
      deleted_root_with_child = create_root(reply_to_post_number: 1)
      create_child(deleted_root_with_child)
      delete_post(deleted_leaf)
      delete_post(deleted_root_with_child)

      loader = described_class.new(topic: topic, guardian: Fabricate(:admin).guardian)

      expect(loader.root_posts_scope("old").pluck(:id)).to eq(
        [deleted_leaf.id, deleted_root_with_child.id],
      )
    end

    it "uses requester-aware post type visibility for direct children" do
      whisper_group = Fabricate(:group)
      whisperer = Fabricate(:user, refresh_auto_groups: true)
      whisper_group.add(whisperer)
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s

      regular_child_root = create_root
      moderator_child_root = create_root
      small_action_child_root = create_root
      whisper_child_root = create_root
      action_whisper_child_root = create_root

      create_child(regular_child_root)
      create_child(moderator_child_root, post_type: Post.types[:moderator_action])
      create_child(small_action_child_root, post_type: Post.types[:small_action])
      create_child(whisper_child_root, post_type: Post.types[:whisper])
      create_child(
        action_whisper_child_root,
        post_type: Post.types[:whisper],
        action_code: "assigned",
      )

      [
        regular_child_root,
        moderator_child_root,
        small_action_child_root,
        whisper_child_root,
        action_whisper_child_root,
      ].each { |root| delete_post(root) }

      ordinary_loader = described_class.new(topic: topic, guardian: user.guardian)
      whisperer_loader = described_class.new(topic: topic, guardian: whisperer.guardian)

      expect(ordinary_loader.root_posts_scope("old").pluck(:id)).to eq(
        [regular_child_root.id, moderator_child_root.id],
      )
      expect(whisperer_loader.root_posts_scope("old").pluck(:id)).to eq(
        [regular_child_root.id, moderator_child_root.id, whisper_child_root.id],
      )
    end

    it "filters before page boundaries for every root sort" do
      eligible_roots = 5.times.map { |index| create_root(like_count: index + 1) }
      hidden_roots = 4.times.map { |index| create_root(like_count: index + 10) }
      hidden_roots.each { |root| delete_post(root) }
      loader = described_class.new(topic: topic, guardian: user.guardian)

      %w[old new top hot].each do |sort|
        paged_ids =
          3.times.flat_map do |page|
            loader.root_posts_scope(sort).offset(page * 2).limit(2).pluck(:id)
          end

        expect(paged_ids).to contain_exactly(*eligible_roots.map(&:id))
      end
    end
  end

  describe "#promote_pinned_roots" do
    it "uses nonstaff root eligibility for pins outside the input page" do
      deleted_leaf = create_root
      deleted_root_with_child = create_root(reply_to_post_number: 1)
      child = create_child(deleted_root_with_child)
      delete_post(deleted_leaf)
      delete_post(deleted_root_with_child)
      pinned_ids = [deleted_leaf.id, deleted_root_with_child.id]

      ordinary_loader = described_class.new(topic: topic, guardian: user.guardian)
      staff_loader = described_class.new(topic: topic, guardian: Fabricate(:admin).guardian)

      expect(ordinary_loader.promote_pinned_roots([], pinned_ids).map(&:id)).to eq(
        [deleted_root_with_child.id],
      )
      expect(ordinary_loader.promote_pinned_roots([], pinned_ids).first).to have_attributes(
        deleted_at: be_present,
        post_number: deleted_root_with_child.post_number,
      )
      expect(child.reply_to_post_number).to eq(deleted_root_with_child.post_number)
      expect(staff_loader.promote_pinned_roots([], pinned_ids)).to eq([])
    end

    it "leaves a staff-visible deleted pin in its original input-page position" do
      first_root = create_root
      deleted_pinned_root = create_root
      last_root = create_root
      delete_post(deleted_pinned_root)
      loader = described_class.new(topic: topic, guardian: Fabricate(:admin).guardian)

      promoted =
        loader.promote_pinned_roots(
          [first_root, deleted_pinned_root, last_root],
          [deleted_pinned_root.id],
        )

      expect(promoted.map(&:id)).to eq([first_root.id, deleted_pinned_root.id, last_root.id])
    end
  end

  describe "root visibility through withdrawn descendants" do
    it "retains deleted roots with surviving descendants through reparented replies" do
      root = create_root
      deleted_child = create_child(root)
      withdrawn = create_child(deleted_child)
      surviving_child = create_child(withdrawn)

      empty_root = create_root
      empty_withdrawn = create_child(empty_root)

      [root, deleted_child, withdrawn, empty_root, empty_withdrawn].each do |post|
        post.update_columns(deleted_at: Time.current, deleted_by_id: user.id)
      end

      withdrawn.upsert_custom_fields(PostDestroyer::IMMEDIATELY_WITHDRAWN => true)
      empty_withdrawn.upsert_custom_fields(PostDestroyer::IMMEDIATELY_WITHDRAWN => true)

      loader = described_class.new(topic: topic, guardian: Guardian.new)

      expect(loader.withdrawn_parent_map[withdrawn.post_number]).to eq(deleted_child.post_number)

      expect(
        loader
          .apply_visibility(topic.posts.with_deleted.where(id: surviving_child.id))
          .first
          .reply_to_post_number,
      ).to eq(deleted_child.post_number)

      expect(loader.root_posts_scope("old").pluck(:id)).to contain_exactly(root.id)
      expect(loader.total_root_count).to eq(1)
    end
  end

  describe "#hot_preload_candidate_rows" do
    it "uses indexed physical parent lookups for ordinary and reparented children" do
      root = create_root
      withdrawn = create_child(root)
      direct_child = create_child(root)
      surviving_child = create_child(withdrawn)

      withdrawn.update_columns(deleted_at: Time.current, deleted_by_id: user.id)
      withdrawn.upsert_custom_fields(PostDestroyer::IMMEDIATELY_WITHDRAWN => true)

      loader = described_class.new(topic: topic, guardian: Guardian.new)
      candidate_query = nil

      allow(DB).to receive(:query).and_wrap_original do |method, sql, *args|
        candidate_query = sql if sql.include?("WITH RECURSIVE preload_tree")
        method.call(sql, *args)
      end

      rows = loader.hot_preload_candidate_rows([root], 1)

      children = rows.select { |row| row.depth == 1 }

      expect(children.map(&:id)).to contain_exactly(direct_child.id, surviving_child.id)
      expect(children.map(&:reply_to_post_number).uniq).to eq([root.post_number])

      lateral_query = candidate_query.split("CROSS JOIN LATERAL (", 2).last

      expect(lateral_query).to include("FROM posts")
      expect(lateral_query).not_to include("CASE posts.reply_to_post_number")
    end
  end

  describe "#resolve_withdrawn_parents" do
    it "resolves withdrawn ancestors with linear parent-map lookups" do
      loader = described_class.new(topic: nil, guardian: nil)
      parents = (2..51).to_h { |number| [number, number - 1] }
      lookups = 0

      allow(parents).to receive(:[]).and_wrap_original do |method, number|
        lookups += 1
        method.call(number)
      end

      resolved = loader.resolve_withdrawn_parents(parents)

      expect(resolved).to eq(parents.transform_values { 1 })
      expect(lookups).to be <= parents.size * 2
    end

    it "resolves circular ancestor chains with linear parent-map lookups" do
      loader = described_class.new(topic: nil, guardian: nil)
      parents = (2..51).to_h { |number| [number, number + 1] }
      parents[51] = 2
      lookups = 0

      allow(parents).to receive(:[]).and_wrap_original do |method, number|
        lookups += 1
        method.call(number)
      end

      resolved = loader.resolve_withdrawn_parents(parents)

      expect(resolved).to eq(parents.transform_values { nil })
      expect(lookups).to be <= parents.size * 2
    end

    it "preserves terminal ancestors and resolves cycles to nil" do
      loader = described_class.new(topic: nil, guardian: nil)

      parents = {
        2 => nil,
        3 => 2,
        4 => 1,
        5 => 4,
        6 => 20,
        7 => 6,
        8 => 9,
        9 => 8,
        10 => 8,
        11 => 11,
        12 => 11,
      }

      expect(loader.resolve_withdrawn_parents(parents)).to eq(
        {
          2 => nil,
          3 => nil,
          4 => 1,
          5 => 1,
          6 => 20,
          7 => 20,
          8 => nil,
          9 => nil,
          10 => nil,
          11 => nil,
          12 => nil,
        },
      )
    end
  end
end
