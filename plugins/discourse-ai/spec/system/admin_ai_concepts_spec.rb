# frozen_string_literal: true

describe "Admin AI concepts" do
  fab!(:admin)
  fab!(:vector_def, :cloudflare_embedding_def)

  fab!(:infrastructure) do
    Fabricate(
      :inferred_concept,
      name: "Infrastructure",
      description: "Cloud infrastructure, servers, and deployment platforms",
      status: :active,
    )
  end
  fab!(:kubernetes) do
    Fabricate(
      :inferred_concept,
      name: "Kubernetes",
      parent: infrastructure,
      description: "Container orchestration, clusters, and workloads",
      aliases: %w[k8s-cluster kube],
      status: :active,
    )
  end
  fab!(:helm) do
    Fabricate(
      :inferred_concept,
      name: "Helm",
      parent: kubernetes,
      description: "Package manager for Kubernetes charts",
      status: :candidate,
    )
  end
  fab!(:k8s_dup) do
    Fabricate(
      :inferred_concept,
      name: "k8s",
      description: "Short-form duplicate for Kubernetes",
      status: :candidate,
    )
  end
  fab!(:service_mesh) do
    Fabricate(
      :inferred_concept,
      name: "Service Mesh",
      description: "East-west traffic management and mTLS",
      aliases: ["istio"],
      status: :candidate,
    )
  end
  fab!(:legacy_vm) do
    Fabricate(
      :inferred_concept,
      name: "Legacy VM",
      description: "Retired virtual machine deployments",
      status: :retired,
    )
  end

  fab!(:k8s_topic) { Fabricate(:topic, title: "Deploying Discourse clusters on Kubernetes") }
  fab!(:helm_topic) { Fabricate(:topic, title: "Zero-downtime Helm rollouts in production") }
  fab!(:k8s_post) { Fabricate(:post, topic: k8s_topic) }

  fab!(:primary_topic_concept) do
    InferredConceptTopic.create!(
      inferred_concept: kubernetes,
      topic: k8s_topic,
      relevance: 0.95,
      primary: true,
    )
  end

  fab!(:secondary_topic_concept) do
    InferredConceptTopic.create!(
      inferred_concept: kubernetes,
      topic: helm_topic,
      relevance: 0.82,
      primary: false,
    )
  end

  fab!(:helm_topic_concept) do
    InferredConceptTopic.create!(
      inferred_concept: helm,
      topic: helm_topic,
      relevance: 0.91,
      primary: true,
    )
  end

  fab!(:post_concept) do
    InferredConceptPost.create!(
      inferred_concept: kubernetes,
      post: k8s_post,
      relevance: 0.88,
      primary: false,
    )
  end

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
    SiteSetting.inferred_concepts_enabled = true

    sign_in(admin)
  end

  # parity: plugin-ai.concepts.list
  # parity: plugin-ai.concepts.merge
  it "lists, inspects, and merges inferred concepts" do
    visit "/admin/plugins/discourse-ai/ai-concepts"

    expect(page).to have_css(".ai-concepts-list__table")
    expect(page).to have_no_css(".ai-concepts-list__table th", text: "Posts")
    expect(page).to have_css("[data-concept-id='#{kubernetes.id}']", text: "Kubernetes")
    expect(page).to have_css("[data-concept-id='#{kubernetes.id}']", text: "k8s-cluster")
    expect(page).to have_css("[data-concept-id='#{helm.id}']", text: "Helm")
    expect(page).to have_css("[data-concept-id='#{k8s_dup.id}']", text: "k8s")
    expect(page).to have_css("[data-concept-id='#{service_mesh.id}']", text: "Service Mesh")
    expect(page).to have_css("[data-concept-id='#{legacy_vm.id}']", text: "Legacy VM")

    find("[data-concept-id='#{kubernetes.id}'] .ai-concepts-list__edit-btn").click

    expect(page).to have_css(".ai-concept-editor__form")
    expect(
      PageObjects::Components::SelectKit.new(".ai-concept-editor__parent-chooser"),
    ).to have_selected_name("Infrastructure")
    expect(page).to have_css(".ai-concept-editor__children-card", text: "Helm")
    expect(page).to have_css(".ai-concept-editor__neighbors-card")
    expect(page).to have_css(".ai-concept-editor__co-occurring-card", text: "Helm")
    expect(page).to have_css(
      ".ai-concept-editor__topics-card .admin-config-area-card__title",
      text: "2",
    )
    expect(page).to have_css(
      ".ai-concept-editor__topics-card",
      text: "Deploying Discourse clusters on Kubernetes",
    )
    expect(page).to have_css(".ai-concept-editor__topic-concepts .ai-concept-pill", text: "Helm")

    find(".ai-concept-editor .back-button").click

    expect(page).to have_css(".ai-concepts-list__table")
    find("[data-concept-id='#{k8s_dup.id}'] .ai-concepts-list__actions-menu").click
    find(".ai-concepts-list__merge-btn").click

    expect(page).to have_css(".ai-concept-merge-modal")
    merge_target =
      PageObjects::Components::SelectKit.new(
        ".ai-concept-merge-modal .ai-concept-merge-modal__target-chooser",
      )
    merge_target.expand
    merge_target.search("Kubernetes")
    merge_target.select_row_by_name("Kubernetes")
    find(".ai-concept-merge-modal__submit").click

    expect(page).to have_no_css(".ai-concept-merge-modal")
    expect(page).to have_css(
      "[data-concept-id='#{k8s_dup.id}'] .ai-concept-status[data-status='retired']",
    )
    expect(k8s_dup.reload).to be_retired
    expect(kubernetes.reload.aliases).to include("k8s")
  end

  # parity: plugin-ai.concepts.list.filter
  it "filters concepts without reloading the page or losing search focus" do
    visit "/admin/plugins/discourse-ai/ai-concepts"

    expect(page).to have_css("[data-concept-id='#{kubernetes.id}']")
    expect(page).to have_css("[data-concept-id='#{service_mesh.id}']")

    search_input = find(".d-filter-controls__input")
    search_input.click
    search_input.send_keys("kuber")

    expect(page).to have_css("[data-concept-id='#{kubernetes.id}']")
    expect(page).to have_no_css("[data-concept-id='#{service_mesh.id}']")
    expect(page).to have_current_path(/filter=kuber/)
    expect(
      page.evaluate_script("document.activeElement.matches('.d-filter-controls__input')"),
    ).to eq(true)

    find(".d-filter-controls__reset").click

    expect(page).to have_css("[data-concept-id='#{service_mesh.id}']")
    expect(page).to have_no_current_path(/filter=/)
  end

  it "links from a concept to /filter and supports multi-concept filtering" do
    untagged_topic = Fabricate(:topic, title: "General community discussion without concepts")
    topic_list = PageObjects::Components::TopicList.new
    topic_query_filter = PageObjects::Components::TopicQueryFilter.new

    visit "/admin/plugins/discourse-ai/ai-concepts/#{kubernetes.id}/edit"

    find(".ai-concept-editor__filter-link").click

    expect(page).to have_current_path("/filter?q=concept%3Akubernetes")
    expect(topic_query_filter).to have_input_text("concept:kubernetes")
    expect(topic_list).to have_topic(k8s_topic)
    expect(topic_list).to have_topic(helm_topic)
    expect(topic_list).to have_no_topic(untagged_topic)

    topic_query_filter.fill_in("concept:kubernetes+helm")

    expect(topic_list).to have_topic(helm_topic)
    expect(topic_list).to have_no_topic(k8s_topic)
    expect(topic_list).to have_no_topic(untagged_topic)
  end

  # parity: plugin-ai.concepts.promote-to-tag
  it "promotes a concept to a tag with confirmation modal" do
    SiteSetting.tagging_enabled = true

    visit "/admin/plugins/discourse-ai/ai-concepts/#{kubernetes.id}/edit"

    expect(page).to have_css(".ai-concept-editor__promote-tag-btn")
    screenshot_marker(label: "ai-concept-promote-tag-button", only: :desktop)

    find(".ai-concept-editor__promote-tag-btn").click

    expect(page).to have_css(".ai-concept-promote-tag-modal")
    expect(page).to have_css(".ai-concept-promote-tag-modal__summary", text: "up to 2 topics")
    expect(find('.ai-concept-promote-tag-modal input[name="tag_name"]').value).to eq("kubernetes")
    expect(find('.ai-concept-promote-tag-modal textarea[name="tag_description"]').value).to eq(
      "Container orchestration, clusters, and workloads",
    )
    screenshot_marker(label: "ai-concept-promote-tag-modal", only: :desktop)

    expect do
      find(".ai-concept-promote-tag-modal__submit").click

      expect(page).to have_no_css(".ai-concept-promote-tag-modal")
      expect(page).to have_css(".fk-d-toasts", text: 'Created tag "kubernetes"')
    end.to change { Jobs::PromoteInferredConceptToTag.jobs.size }.by(1)

    job_args = Jobs::PromoteInferredConceptToTag.jobs.last["args"].first.symbolize_keys
    Jobs::PromoteInferredConceptToTag.new.execute(job_args)

    tag = Tag.find_by!(name: "kubernetes")
    expect(tag.description).to eq("Container orchestration, clusters, and workloads")
    expect(tag.staff_topic_count).to eq(2)
    expect(k8s_topic.reload.tags).to contain_exactly(tag)
    expect(helm_topic.reload.tags).to contain_exactly(tag)
  end

  # parity: plugin-ai.concepts.seed
  it "explains and starts initial concept seeding from the empty state" do
    InferredConceptTopic.delete_all
    InferredConceptPost.delete_all
    InferredConcept.update_all(parent_id: nil)
    InferredConcept.delete_all
    DiscourseAi::InferredConcepts::Seeder.reset_status!

    visit "/admin/plugins/discourse-ai/ai-concepts"

    expect(page).to have_css(".ai-concepts-list__empty-description")
    expect(page).to have_css(".ai-concepts-list__seed-btn")

    expect do
      find(".ai-concepts-list__seed-btn").click
      expect(page).to have_css(".ai-concepts-list__seed-status")
    end.to change { Jobs::SeedInferredConcepts.jobs.size }.by(1)

    expect(page).to have_css(".ai-concepts-list__refresh-btn")
  ensure
    DiscourseAi::InferredConcepts::Seeder.reset_status!
  end

  # parity: plugin-ai.concepts.tree
  it "explores the hierarchy in the tree and depth map views and detaches a nested concept" do
    visit "/admin/plugins/discourse-ai/ai-concepts"

    find("[data-view='tree']").click

    expect(page).to have_css(".ai-concepts-summary")
    expect(page).to have_css(
      ".ai-concepts-tree__row[data-concept-id='#{kubernetes.id}']",
      text: "Kubernetes",
    )
    expect(page).to have_no_css(".ai-concepts-tree__row[data-concept-id='#{legacy_vm.id}']")

    find("[data-view='depth_map']").click
    find(".ai-concepts-depth-map__cell[data-concept-id='#{helm.id}']").click

    expect(page).to have_css(".ai-concepts-inspector__name", text: "Helm")
    expect(page).to have_css(
      ".ai-concepts-inspector__description",
      text: "Package manager for Kubernetes charts",
    )

    find(".ai-concepts-inspector__detach-btn").click

    expect(page).to have_no_css(".ai-concepts-depth-map__cell[data-concept-id='#{helm.id}']")
    expect(helm.reload.parent_id).to be_nil
  end

  # parity: plugin-ai.concepts.edit
  it "shows a concept's lineage on its edit page and opens it in the depth map" do
    visit "/admin/plugins/discourse-ai/ai-concepts/#{helm.id}/edit"

    expect(page).to have_css(
      ".ai-concept-editor__hierarchy-card .ai-concepts-lineage__ancestor",
      text: "Infrastructure",
    )

    find(".ai-concept-editor__depth-map-link").click

    expect(page).to have_css(".ai-concepts-inspector__name", text: "Helm")
    expect(page).to have_css(
      ".ai-concepts-depth-map__cell[data-concept-id='#{helm.id}'][aria-pressed='true']",
    )
  end
end
