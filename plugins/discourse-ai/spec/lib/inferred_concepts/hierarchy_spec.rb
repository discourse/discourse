# frozen_string_literal: true

RSpec.describe DiscourseAi::InferredConcepts::Hierarchy do
  fab!(:l1) { Fabricate(:inferred_concept, name: "Platform", status: :active) }
  fab!(:l2) { Fabricate(:inferred_concept, name: "Containers", parent: l1, status: :active) }
  fab!(:l3) { Fabricate(:inferred_concept, name: "Docker", parent: l2, status: :active) }
  fab!(:l4) { Fabricate(:inferred_concept, name: "Networking", parent: l3, status: :active) }

  describe ".ancestors_for and .depths_for" do
    it "returns ordered root-to-parent ancestor chains and 0-indexed depths" do
      ancestors = described_class.ancestors_for([l1.id, l4.id])

      expect(ancestors[l1.id]).to eq([])
      expect(ancestors[l4.id].map { |a| a[:name] }).to eq(%w[Platform Containers Docker])

      depths = described_class.depths_for([l1.id, l2.id, l3.id, l4.id])
      expect(depths).to eq({ l1.id => 0, l2.id => 1, l3.id => 2, l4.id => 3 })
    end
  end

  describe ".subtree_height" do
    it "computes downward height ignoring retired descendants" do
      retired_leaf = Fabricate(:inferred_concept, name: "Legacy", parent: l4, status: :retired)

      expect(described_class.subtree_height(l4.id)).to eq(0)
      expect(described_class.subtree_height(l3.id)).to eq(1)
      expect(described_class.subtree_height(l1.id)).to eq(3)
      expect(retired_leaf.parent_id).to eq(l4.id)
    end
  end

  describe ".clamp_parent_for_depth" do
    it "preserves shallow parents and clamps parents at or past max_depth" do
      expect(described_class.clamp_parent_for_depth(l3, max_depth: 3)).to eq(l3)
      expect(described_class.clamp_parent_for_depth(l4, max_depth: 3)).to eq(l3)

      l5 = Fabricate(:inferred_concept, name: "Reverse Proxy", parent: l4, status: :active)
      expect(described_class.clamp_parent_for_depth(l5, max_depth: 3)).to eq(l3)
    end

    it "returns nil for retired parents" do
      retired = Fabricate(:inferred_concept, name: "Retired", status: :retired)
      expect(described_class.clamp_parent_for_depth(retired)).to be_nil
    end
  end

  describe ".usage_inversion?" do
    it "flags high-usage concepts being placed under much smaller parents" do
      expect(described_class.usage_inversion?(concept_usage: 689, parent_usage: 60)).to eq(true)
      expect(described_class.usage_inversion?(concept_usage: 20, parent_usage: 5)).to eq(true)
      expect(described_class.usage_inversion?(concept_usage: 19, parent_usage: 1)).to eq(false)
      expect(described_class.usage_inversion?(concept_usage: 40, parent_usage: 25)).to eq(false)
    end
  end
end
