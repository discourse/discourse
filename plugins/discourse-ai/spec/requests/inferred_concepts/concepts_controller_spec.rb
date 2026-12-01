# frozen_string_literal: true

RSpec.describe DiscourseAi::InferredConcepts::ConceptsController do
  fab!(:admin)
  fab!(:user)
  fab!(:group)
  fab!(:public_category, :category)
  fab!(:private_category) { Fabricate(:private_category, group: group) }
  fab!(:vector_def, :cloudflare_embedding_def)

  fab!(:kubernetes) do
    Fabricate(
      :inferred_concept,
      name: "Kubernetes",
      slug: "kubernetes",
      aliases: %w[k8s kube],
      status: :active,
    )
  end
  fab!(:k8s_ops) do
    Fabricate(
      :inferred_concept,
      name: "Kubernetes Operations",
      slug: "kubernetes-operations",
      status: :active,
    )
  end
  fab!(:helm_cand) { Fabricate(:inferred_concept, name: "Helm", slug: "helm", status: :candidate) }
  fab!(:retired_vm) do
    Fabricate(:inferred_concept, name: "Legacy VM", slug: "legacy-vm", status: :retired)
  end

  fab!(:public_topic) { Fabricate(:topic, category: public_category) }
  fab!(:private_topic) { Fabricate(:topic, category: private_category) }
  fab!(:deleted_topic) { Fabricate(:topic, category: public_category, deleted_at: 1.day.ago) }

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
    SiteSetting.inferred_concepts_enabled = true

    InferredConceptTopic.create!(inferred_concept: kubernetes, topic: public_topic)
    InferredConceptTopic.create!(inferred_concept: kubernetes, topic: private_topic)
    InferredConceptTopic.create!(inferred_concept: kubernetes, topic: deleted_topic)
    InferredConceptTopic.create!(inferred_concept: k8s_ops, topic: private_topic)
    InferredConceptTopic.create!(inferred_concept: helm_cand, topic: public_topic)
    InferredConceptTopic.create!(inferred_concept: retired_vm, topic: public_topic)
  end

  describe "#search" do
    it "returns 404 when inferred concepts are disabled" do
      SiteSetting.inferred_concepts_enabled = false

      get "/discourse-ai/concepts/filter/search.json"
      expect(response.status).to eq(404)
    end

    it "returns active concepts only and filters by name, slug, and alias with exact matches first" do
      get "/discourse-ai/concepts/filter/search.json"

      expect(response.status).to eq(200)
      names = response.parsed_body["results"].map { |r| r["name"] }
      expect(names).to contain_exactly("Kubernetes", "Kubernetes Operations")
      expect(names).not_to include("Helm", "Legacy VM")

      get "/discourse-ai/concepts/filter/search.json", params: { q: "k8s" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["results"].map { |r| r["slug"] }).to eq(["kubernetes"])

      get "/discourse-ai/concepts/filter/search.json", params: { q: "kubernetes" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["results"].map { |r| r["slug"] }).to eq(
        %w[kubernetes kubernetes-operations],
      )
    end

    it "counts only topics visible to the current guardian" do
      sign_in(user)
      get "/discourse-ai/concepts/filter/search.json"

      by_slug = response.parsed_body["results"].index_by { |r| r["slug"] }
      expect(by_slug["kubernetes"]["count"]).to eq(1)
      expect(by_slug["kubernetes-operations"]["count"]).to eq(0)

      sign_in(admin)
      get "/discourse-ai/concepts/filter/search.json"

      admin_by_slug = response.parsed_body["results"].index_by { |r| r["slug"] }
      expect(admin_by_slug["kubernetes"]["count"]).to eq(2)
      expect(admin_by_slug["kubernetes-operations"]["count"]).to eq(1)
    end
  end
end
