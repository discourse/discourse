# frozen_string_literal: true

RSpec.describe DiscourseAi::InferredConcepts::TopicsFilter do
  fab!(:admin)
  fab!(:user)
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

  fab!(:helm) { Fabricate(:inferred_concept, name: "Helm", slug: "helm", status: :active) }
  fab!(:docker) { Fabricate(:inferred_concept, name: "Docker", slug: "docker", status: :candidate) }
  fab!(:multi_word) do
    Fabricate(:inferred_concept, name: "WebRTC rooms", slug: "webrtc-rooms", status: :active)
  end
  fab!(:cloud_storage) do
    Fabricate(:inferred_concept, name: "Cloud Storage", slug: "cloud-storage", status: :active)
  end
  fab!(:auth_sso) do
    Fabricate(:inferred_concept, name: "Auth, SSO", slug: "auth-sso", status: :active)
  end
  fab!(:legacy_vm) do
    Fabricate(:inferred_concept, name: "Legacy VM", slug: "legacy-vm", status: :retired)
  end

  fab!(:k8s_topic, :topic)
  fab!(:helm_topic, :topic)
  fab!(:both_topic, :topic)
  fab!(:docker_topic, :topic)
  fab!(:webrtc_topic, :topic)
  fab!(:webrtc_helm_topic, :topic)
  fab!(:cloud_topic, :topic)
  fab!(:auth_helm_topic, :topic)
  fab!(:retired_only_topic, :topic)
  fab!(:untagged_topic, :topic)

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
    SiteSetting.inferred_concepts_enabled = true

    InferredConceptTopic.create!(inferred_concept: kubernetes, topic: k8s_topic)
    InferredConceptTopic.create!(inferred_concept: helm, topic: helm_topic)
    InferredConceptTopic.create!(inferred_concept: kubernetes, topic: both_topic)
    InferredConceptTopic.create!(inferred_concept: helm, topic: both_topic)
    InferredConceptTopic.create!(inferred_concept: docker, topic: docker_topic)
    InferredConceptTopic.create!(inferred_concept: multi_word, topic: webrtc_topic)
    InferredConceptTopic.create!(inferred_concept: multi_word, topic: webrtc_helm_topic)
    InferredConceptTopic.create!(inferred_concept: helm, topic: webrtc_helm_topic)
    InferredConceptTopic.create!(inferred_concept: cloud_storage, topic: cloud_topic)
    InferredConceptTopic.create!(inferred_concept: auth_sso, topic: auth_helm_topic)
    InferredConceptTopic.create!(inferred_concept: helm, topic: auth_helm_topic)
    InferredConceptTopic.create!(inferred_concept: legacy_vm, topic: retired_only_topic)
  end

  def filter(query, guardian: user.guardian)
    TopicsFilter.new(guardian:).filter_from_query_string(query).pluck(:id)
  end

  describe "concept: and concepts: filters" do
    it "matches a single concept by slug, case-insensitive name, alias, and quoted name" do
      expect(filter("concept:kubernetes")).to contain_exactly(k8s_topic.id, both_topic.id)
      expect(filter("concepts:Kubernetes")).to contain_exactly(k8s_topic.id, both_topic.id)
      expect(filter("concept:k8s")).to contain_exactly(k8s_topic.id, both_topic.id)
      expect(filter('concept:"WebRTC rooms"')).to contain_exactly(
        webrtc_topic.id,
        webrtc_helm_topic.id,
      )
    end

    it "supports quoted multi-word and delimiter-containing names in comma and plus groups" do
      expect(filter('concept:"WebRTC rooms"+helm')).to contain_exactly(webrtc_helm_topic.id)
      expect(filter('concept:helm+"WebRTC rooms"')).to contain_exactly(webrtc_helm_topic.id)
      expect(filter("concept:'WebRTC rooms'+helm")).to contain_exactly(webrtc_helm_topic.id)
      expect(filter('concept:"Auth, SSO"+helm')).to contain_exactly(auth_helm_topic.id)

      expect(filter('concept:"WebRTC rooms",helm')).to contain_exactly(
        webrtc_topic.id,
        webrtc_helm_topic.id,
        helm_topic.id,
        both_topic.id,
        auth_helm_topic.id,
      )
      expect(filter('concept:"WebRTC rooms","Cloud Storage"')).to contain_exactly(
        webrtc_topic.id,
        webrtc_helm_topic.id,
        cloud_topic.id,
      )

      negated = filter('-concept:"WebRTC rooms"+helm')
      expect(negated).to include(webrtc_topic.id, helm_topic.id)
      expect(negated).not_to include(webrtc_helm_topic.id)

      expect(filter('concept:"WebRTC rooms"extra')).to be_empty
      expect(filter('concept:"WebRTC rooms')).to be_empty
      expect(filter('concept:"WebRTC rooms",helm+docker')).to be_empty
    end

    it "treats a quoted concept name as one condition at the filter limit" do
      kubernetes.update!(name: "C++")
      query = Array.new(19, "status:open").join(" ")

      expect(filter("#{query} concept:\"C++\"")).to contain_exactly(k8s_topic.id, both_topic.id)
    end

    it "counts unquoted concept names containing apostrophes separately" do
      kubernetes.update!(name: "Kubernetes's")
      helm.update!(name: "Helm's")
      query = Array.new(19, "status:open").join(" ")

      expect { filter("#{query} concept:Kubernetes's+Helm's") }.to raise_error(
        Discourse::InvalidParameters,
      )
    end

    it "matches any concept when comma-separated" do
      expect(filter("concept:kubernetes,helm")).to contain_exactly(
        k8s_topic.id,
        helm_topic.id,
        both_topic.id,
        webrtc_helm_topic.id,
        auth_helm_topic.id,
      )
      expect(filter("concept:kubernetes,unknown-concept")).to contain_exactly(
        k8s_topic.id,
        both_topic.id,
      )
    end

    it "matches all concepts when plus-separated or repeated as multiple tokens" do
      expect(filter("concept:kubernetes+helm")).to contain_exactly(both_topic.id)
      expect(filter("concept:kubernetes concept:helm")).to contain_exactly(both_topic.id)
    end

    it "supports negation with -, including comma and plus groups" do
      expect(filter("-concept:kubernetes")).not_to include(k8s_topic.id, both_topic.id)
      expect(filter("-concept:kubernetes")).to include(helm_topic.id, untagged_topic.id)

      expect(filter("-concept:kubernetes,helm")).not_to include(
        k8s_topic.id,
        helm_topic.id,
        both_topic.id,
      )
      expect(filter("-concept:kubernetes,helm")).to include(docker_topic.id, untagged_topic.id)

      expect(filter("-concept:kubernetes+helm")).to include(k8s_topic.id, helm_topic.id)
      expect(filter("-concept:kubernetes+helm")).not_to include(both_topic.id)

      expect(filter("-concept:nonexistent")).to include(k8s_topic.id, untagged_topic.id)
    end

    it "returns no topics for unknown concepts, unknown members of + groups, or mixed delimiters" do
      expect(filter("concept:nonexistent")).to be_empty
      expect(filter("concept:kubernetes+nonexistent")).to be_empty
      expect(filter("concept:kubernetes,helm+docker")).to be_empty
    end

    it "allows non-retired candidate concepts and excludes retired concepts" do
      expect(filter("concept:docker")).to contain_exactly(docker_topic.id)
      expect(filter("concept:legacy-vm")).to be_empty
    end

    it "includes topics of non-retired descendant concepts" do
      helm.update!(parent: kubernetes)
      legacy_vm.update!(parent: helm)

      expect(filter("concept:kubernetes")).to contain_exactly(
        k8s_topic.id,
        both_topic.id,
        helm_topic.id,
        webrtc_helm_topic.id,
        auth_helm_topic.id,
      )
      expect(filter("concept:helm")).not_to include(k8s_topic.id, retired_only_topic.id)
      expect(filter("-concept:kubernetes")).not_to include(helm_topic.id)
    end

    it "treats concept: as a no-op when inferred concepts are disabled" do
      SiteSetting.inferred_concepts_enabled = false

      expect(filter("concept:kubernetes")).to include(
        k8s_topic.id,
        helm_topic.id,
        untagged_topic.id,
      )
    end
  end

  describe ".option_info" do
    it "exposes concept: options when enabled and hides them when disabled" do
      concept_option = TopicsFilter.option_info(user.guardian).find { |o| o[:name] == "concept:" }

      expect(concept_option).to include(
        name: "concept:",
        alias: "concepts:",
        priority: 1,
        type: "concept",
        chip_merge: {
          mode: "all",
          quoted: true,
        },
      )
      expect(concept_option[:delimiters].map { |d| d[:name] }).to eq(%w[, +])
      expect(concept_option[:prefixes].map { |p| p[:name] }).to eq(%w[-])

      SiteSetting.inferred_concepts_enabled = false
      disabled_option = TopicsFilter.option_info(user.guardian).find { |o| o[:name] == "concept:" }
      expect(disabled_option).to be_nil
    end
  end
end
