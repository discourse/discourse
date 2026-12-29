# frozen_string_literal: true

describe "Admin AI concepts" do
  include ThemeScreenshotMarker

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
    expect(PageObjects::Components::AiSelect.within("#control-parent_id")).to have_selected_name(
      "Infrastructure",
    )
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
    PageObjects::Components::AiSelect.within(".ai-concept-merge-modal").pick_name("Kubernetes")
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

  # parity: plugin-ai.concepts.activity
  it "explores the concept activity treemap, details inspector, and group zoom" do
    SiteSetting.inferred_concepts_enabled = true
    model_name = DiscourseAi::Sentiment::PostClassification.active_model_name_for(:sentiment)
    participants = [admin] + Array.new(3) { Fabricate(:user) }

    groups_data = [
      {
        name: "Community platform migration",
        children: [
          {
            name: "Content localization",
            views: 1706,
            topics: ["Planning multi-locale topic URLs", "Fallback strategy for translated titles"],
            sentiment: {
              positive: 0.85,
              neutral: 0.1,
              negative: 0.05,
            },
          },
          {
            name: "Forum taxonomy restructuring",
            views: 940,
            topics: ["Mapping legacy boards to categories"],
            sentiment: {
              positive: 0.2,
              neutral: 0.65,
              negative: 0.15,
            },
          },
          {
            name: "Sandbox to production promotion",
            views: 680,
            topics: ["Checklist for theme staging cutover"],
            sentiment: {
              positive: 0.1,
              neutral: 0.2,
              negative: 0.7,
            },
          },
        ],
      },
      {
        name: "AI & automation",
        children: [
          {
            name: "AI agent content disclosure",
            views: 910,
            topics: ["Labeling automated replies clearly"],
            sentiment: {
              positive: 0.15,
              neutral: 0.15,
              negative: 0.7,
            },
          },
          {
            name: "AI-generated solicitation spam",
            views: 718,
            topics: ["Detecting promotional drafts early"],
            sentiment: {
              positive: 0.05,
              neutral: 0.1,
              negative: 0.85,
            },
          },
          {
            name: "LLM provider configuration",
            views: 520,
            topics: ["Tuning fallback models under rate limits"],
            sentiment: {
              positive: 0.78,
              neutral: 0.17,
              negative: 0.05,
            },
          },
        ],
      },
      {
        name: "Client & mobile experience",
        children: [
          {
            name: "Mobile tab bar navigation",
            views: 548,
            topics: ["Improving thumb reach for composer action"],
            sentiment: {
              positive: 0.8,
              neutral: 0.15,
              negative: 0.05,
            },
          },
          {
            name: "Native client UX pattern design",
            views: 512,
            topics: ["Consistent pull-to-refresh gestures"],
            sentiment: {
              positive: 0.3,
              neutral: 0.55,
              negative: 0.15,
            },
          },
          {
            name: "Desktop PWA navigation",
            views: 408,
            topics: ["Handling back button history cleanly"],
            sentiment: {
              positive: 0.72,
              neutral: 0.2,
              negative: 0.08,
            },
          },
        ],
      },
    ]

    standalone_data = [
      {
        name: "WebRTC voice/video rooms",
        views: 488,
        topics: ["Echo cancellation tips for browser calls"],
        sentiment: {
          positive: 0.82,
          neutral: 0.13,
          negative: 0.05,
        },
      },
      {
        name: "Docker self-hosting",
        views: 467,
        topics: ["Upgrading Postgres cleanly with launcher"],
        sentiment: {
          positive: 0.25,
          neutral: 0.6,
          negative: 0.15,
        },
      },
      {
        name: "Gamification leaderboard",
        views: 414,
        topics: ["Balancing point weights for helpful replies"],
        sentiment: {
          positive: 0.76,
          neutral: 0.18,
          negative: 0.06,
        },
      },
      {
        name: "Cloudflare integration",
        views: 406,
        topics: ["Cache rules for anonymous topic lists"],
        sentiment: {
          positive: 0.12,
          neutral: 0.2,
          negative: 0.68,
        },
      },
    ]

    seed_concept_activity =
      lambda do |entry, parent: nil|
        concept = Fabricate(:inferred_concept, name: entry[:name], parent: parent, status: :active)
        entry[:topics].each_with_index do |title, topic_index|
          topic = Fabricate(:topic, title: title)
          InferredConceptTopic.create!(
            inferred_concept: concept,
            topic: topic,
            relevance: 0.9,
            primary: true,
          )
          TopicViewStat.create!(
            topic_id: topic.id,
            viewed_at: Time.zone.today,
            anonymous_views: 5,
            logged_in_views: (entry[:views] / entry[:topics].size) + (topic_index.zero? ? 1 : 0),
          )
          post_authors =
            if entry[:name] == "Content localization" && topic_index.zero?
              participants
            else
              [admin]
            end
          post_authors.each do |participant|
            created_post = Fabricate(:post, topic: topic, user: participant)
            ClassificationResult.create!(
              target: created_post,
              classification_type: "sentiment",
              model_used: model_name,
              classification: entry[:sentiment],
            )
          end
        end
        concept
      end

    groups_data.each do |group_entry|
      parent_concept = Fabricate(:inferred_concept, name: group_entry[:name], status: :active)
      group_entry[:children].each do |child_entry|
        seed_concept_activity.call(child_entry, parent: parent_concept)
      end
    end
    standalone_data.each { |entry| seed_concept_activity.call(entry) }

    visit "/admin/reports/concept_activity"

    expect(page).to have_css(".ai-concepts-activity__group", count: 3)
    expect(page).to have_css(".ai-concepts-activity__tile")
    expect(page).to have_css(".ai-concepts-activity__ranking")
    expect(page).to have_css(".ai-concepts-activity__rank-item")
    screenshot_marker(label: "ai-concept-activity-treemap", only: :desktop)

    first(".ai-concepts-activity__rank-item").click

    expect(page).to have_css(".ai-concepts-activity__details")
    expect(page).to have_css(".ai-concepts-activity__topics")
    expect(page).to have_css(".ai-concepts-activity__participants")
    expect(page).to have_css(".ai-concepts-activity__sentiment-bar")
    screenshot_marker(label: "ai-concept-activity-details", only: :desktop)

    find(".ai-concepts-activity__back-btn").click
    first(".ai-concepts-activity__zoom-btn").click

    expect(page).to have_css(".ai-concepts-activity__breadcrumbs")
    screenshot_marker(label: "ai-concept-activity-zoomed", only: :desktop)

    find(".ai-concepts-activity__breadcrumb-link").click
    expect(page).to have_css(".ai-concepts-activity__group", count: 3)

    find(".header-sidebar-toggle button").click
    expect(page).to have_no_css("#d-sidebar")
    screenshot_marker(label: "ai-concept-activity-sidebar-collapsed", only: :desktop)

    first(".ai-concepts-activity__rank-item").click
    expect(page).to have_css(".ai-concepts-activity__details")
    expect(page).to have_css(".ai-concepts-activity__topics")
    screenshot_marker(label: "ai-concept-activity-sidebar-collapsed-details", only: :desktop)

    find(".header-sidebar-toggle button").click
    expect(page).to have_css("#d-sidebar")
  end
end
