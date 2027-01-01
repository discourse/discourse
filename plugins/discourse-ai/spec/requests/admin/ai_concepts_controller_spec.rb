# frozen_string_literal: true

RSpec.describe DiscourseAi::Admin::AiConceptsController do
  fab!(:admin)
  fab!(:user)
  fab!(:vector_def, :cloudflare_embedding_def)

  before do
    enable_current_plugin
    SiteSetting.ai_embeddings_selected_model = vector_def.id
    SiteSetting.ai_embeddings_enabled = true
    SiteSetting.inferred_concepts_enabled = true
    sign_in(admin)
  end

  describe "#index" do
    fab!(:active_concept) do
      Fabricate(
        :inferred_concept,
        name: "Kubernetes",
        description: "Container orchestration platform",
        aliases: %w[k8s kube],
        status: :active,
      )
    end
    fab!(:candidate_concept) do
      Fabricate(:inferred_concept, name: "Edge Caching", description: "CDN", status: :candidate)
    end
    fab!(:retired_concept) { Fabricate(:inferred_concept, name: "Legacy VM", status: :retired) }

    before do
      InferredConceptTopic.create!(inferred_concept: active_concept, topic: Fabricate(:topic))
      InferredConceptTopic.create!(inferred_concept: active_concept, topic: Fabricate(:topic))
      InferredConceptPost.create!(inferred_concept: candidate_concept, post: Fabricate(:post))
    end

    it "rejects non-admin users" do
      sign_in(user)
      get "/admin/plugins/discourse-ai/ai-concepts.json"
      expect(response.status).to eq(404)
    end

    it "lists concepts ordered by usage with counts and metadata" do
      get "/admin/plugins/discourse-ai/ai-concepts.json"
      expect(response.status).to eq(200)

      json = response.parsed_body
      expect(json["ai_concepts"].map { |c| c["name"] }).to eq(
        ["Kubernetes", "Edge Caching", "Legacy VM"],
      )
      expect(json["ai_concepts"].first["topics_count"]).to eq(2)
      expect(json["ai_concepts"].second["posts_count"]).to eq(1)
      expect(json["meta"]["counts"]).to eq({ "active" => 1, "candidate" => 1, "retired" => 1 })
      expect(json["meta"]["enabled"]).to eq(true)
      expect(json["meta"]["embeddings_enabled"]).to eq(true)
      expect(json["meta"]["posts_enabled"]).to eq(false)

      SiteSetting.inferred_concepts_daily_posts_limit = 10
      get "/admin/plugins/discourse-ai/ai-concepts.json"
      expect(response.parsed_body["meta"]["posts_enabled"]).to eq(true)
    end

    it "filters by status, search query across aliases, and orders by name" do
      get "/admin/plugins/discourse-ai/ai-concepts.json",
          params: {
            status: "active",
            filter: "k8s",
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["ai_concepts"].map { |c| c["id"] }).to eq([active_concept.id])

      get "/admin/plugins/discourse-ai/ai-concepts.json",
          params: {
            status: "non_retired",
            order: "name",
          }
      expect(response.parsed_body["ai_concepts"].map { |c| c["name"] }).to eq(
        ["Edge Caching", "Kubernetes"],
      )
    end

    it "paginates results" do
      get "/admin/plugins/discourse-ai/ai-concepts.json", params: { per_page: 2, page: 1 }
      expect(response.parsed_body["ai_concepts"].size).to eq(2)
      expect(response.parsed_body["meta"]["has_more"]).to eq(true)

      get "/admin/plugins/discourse-ai/ai-concepts.json", params: { per_page: 2, page: 2 }
      expect(response.parsed_body["ai_concepts"].size).to eq(1)
      expect(response.parsed_body["meta"]["has_more"]).to eq(false)
    end
  end

  describe "#show" do
    it "returns concept details, child concepts, and visible public tagged topics ordered by relevance" do
      parent = Fabricate(:inferred_concept, name: "Infrastructure", status: :active)
      concept = Fabricate(:inferred_concept, name: "Kubernetes", parent: parent, status: :active)
      child = Fabricate(:inferred_concept, name: "Helm", parent: concept, status: :candidate)

      public_topic = Fabricate(:topic, title: "Public Kubernetes Deployment Guide")
      deleted_topic =
        Fabricate(:topic, title: "Deleted Kubernetes Guide", deleted_at: Time.zone.now)
      pm_topic = Fabricate(:private_message_topic, title: "Private Message Kubernetes Note")

      InferredConceptTopic.create!(
        inferred_concept: concept,
        topic: public_topic,
        relevance: 0.92,
        primary: true,
      )
      InferredConceptTopic.create!(inferred_concept: concept, topic: deleted_topic, relevance: 0.9)
      InferredConceptTopic.create!(inferred_concept: concept, topic: pm_topic, relevance: 0.99)

      get "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}.json"
      expect(response.status).to eq(200)

      json = response.parsed_body
      expect(json["ai_concept"]["parent_name"]).to eq("Infrastructure")
      expect(json["ai_concept"]["children_count"]).to eq(1)
      expect(json["children"].map { |c| c["id"] }).to eq([child.id])
      expect(json["topics_total"]).to eq(1)
      expect(json["topics"].map { |t| t["id"] }).to eq([public_topic.id])
      expect(json["topics"].first["primary"]).to eq(true)
    end

    it "returns topic concept pills, neighbor concepts by cosine similarity, and co-occurring concepts" do
      dim = vector_def.dimensions
      concept = Fabricate(:inferred_concept, name: "Kubernetes", status: :active)
      docker = Fabricate(:inferred_concept, name: "Docker", status: :active)
      helm = Fabricate(:inferred_concept, name: "Helm", status: :candidate)
      retired = Fabricate(:inferred_concept, name: "Legacy VM", status: :retired)

      topic1 = Fabricate(:topic, title: "Kubernetes and Docker with Helm")
      topic2 = Fabricate(:topic, title: "Kubernetes and Helm Overview")
      pm_topic = Fabricate(:private_message_topic, title: "Hidden Private Message Topic")
      deleted_topic =
        Fabricate(:topic, title: "Deleted Concept Test Topic", deleted_at: Time.zone.now)

      [topic1, topic2, pm_topic, deleted_topic].each do |t|
        InferredConceptTopic.create!(inferred_concept: concept, topic: t, primary: true)
      end
      [topic1, topic2].each do |t|
        InferredConceptTopic.create!(inferred_concept: helm, topic: t, primary: false)
      end
      [topic1, pm_topic, deleted_topic].each do |t|
        InferredConceptTopic.create!(inferred_concept: docker, topic: t, primary: false)
      end
      InferredConceptTopic.create!(inferred_concept: retired, topic: topic1, primary: false)

      schema = DiscourseAi::Embeddings::Schema.for(InferredConcept)
      schema.store(concept, [1.0] + [0.0] * (dim - 1), "k8s")
      schema.store(docker, [0.9, 0.4359] + [0.0] * (dim - 2), "docker")
      schema.store(helm, [0.4, 0.9165] + [0.0] * (dim - 2), "helm")
      schema.store(retired, [1.0] + [0.0] * (dim - 1), "retired")

      get "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}.json"
      expect(response.status).to eq(200)

      json = response.parsed_body
      expect(json["topics_total"]).to eq(2)

      topic1_payload = json["topics"].find { |t| t["id"] == topic1.id }
      expect(topic1_payload["concepts"].map { |c| c["name"] }).to contain_exactly(
        "Kubernetes",
        "Docker",
        "Helm",
      )

      expect(json["neighbor_concepts"].map { |c| c["name"] }).to eq(%w[Docker Helm])
      expect(json["neighbor_concepts"].first["similarity"]).to be >
        json["neighbor_concepts"].second["similarity"]

      expect(json["co_occurring_concepts"]).to eq(
        [
          {
            "id" => helm.id,
            "name" => "Helm",
            "status" => "candidate",
            "shared_topics_count" => 2,
          },
          {
            "id" => docker.id,
            "name" => "Docker",
            "status" => "active",
            "shared_topics_count" => 1,
          },
        ],
      )
    end
  end

  describe "#show hierarchy" do
    it "returns the ancestors from the root down and each child's topic count" do
      grandparent = Fabricate(:inferred_concept, name: "Platform")
      parent = Fabricate(:inferred_concept, name: "Containers", parent: grandparent)
      concept = Fabricate(:inferred_concept, name: "Docker", parent: parent)
      child = Fabricate(:inferred_concept, name: "Networking", parent: concept)
      InferredConceptTopic.create!(inferred_concept: child, topic: Fabricate(:topic))

      get "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}.json"

      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["ancestors"]).to eq(
        [
          { "id" => grandparent.id, "name" => "Platform", "status" => "active" },
          { "id" => parent.id, "name" => "Containers", "status" => "active" },
        ],
      )
      expect(json["max_depth"]).to eq(DiscourseAi::InferredConcepts::Hierarchy::MAX_AUTO_DEPTH)
      expect(json["children"]).to eq(
        [{ "id" => child.id, "name" => "Networking", "status" => "active", "topics_count" => 1 }],
      )
    end
  end

  describe "#create" do
    it "creates a concept and enqueues embedding generation" do
      expect do
        post "/admin/plugins/discourse-ai/ai-concepts.json",
             params: {
               ai_concept: {
                 name: "Observability",
                 description: "Metrics, traces, and logs",
                 aliases: %w[o11y telemetry],
                 status: "active",
               },
             }
      end.to change { Jobs::GenerateEmbeddings.jobs.size }.by(1)

      expect(response.status).to eq(201)
      created = InferredConcept.find_by!(name: "Observability")
      expect(created.aliases).to eq(%w[o11y telemetry])
    end

    it "rejects retired parents and blank names" do
      retired = Fabricate(:inferred_concept, name: "Deprecated", status: :retired)

      post "/admin/plugins/discourse-ai/ai-concepts.json",
           params: {
             ai_concept: {
               name: "Child",
               parent_id: retired.id,
             },
           }
      expect(response.status).to eq(422)

      post "/admin/plugins/discourse-ai/ai-concepts.json", params: { ai_concept: { name: "" } }
      expect(response.status).to eq(422)
    end
  end

  describe "#update" do
    it "updates concept attributes, rejects cycles, and deletes embeddings on retire" do
      parent = Fabricate(:inferred_concept, name: "Infrastructure", status: :active)
      child = Fabricate(:inferred_concept, name: "Kubernetes", parent: parent, status: :active)
      DiscourseAi::Embeddings::Schema.for(InferredConcept).store(
        child,
        [0.1] * vector_def.dimensions,
        "child-vec",
      )

      put "/admin/plugins/discourse-ai/ai-concepts/#{parent.id}.json",
          params: {
            ai_concept: {
              parent_id: child.id,
            },
          }
      expect(response.status).to eq(422)

      put "/admin/plugins/discourse-ai/ai-concepts/#{child.id}.json",
          params: {
            ai_concept: {
              status: "retired",
            },
          }
      expect(response.status).to eq(200)
      expect(child.reload).to be_retired
      expect(DiscourseAi::Embeddings::Schema.for(InferredConcept).find_by_target(child)).to be_nil
    end

    it "allows unrelated edits when the existing parent is retired, while still rejecting new retired parents" do
      parent = Fabricate(:inferred_concept, name: "Legacy Platform", status: :retired)
      other_retired = Fabricate(:inferred_concept, name: "Deprecated", status: :retired)
      child = Fabricate(:inferred_concept, name: "Kubernetes", parent: parent, status: :active)

      put "/admin/plugins/discourse-ai/ai-concepts/#{child.id}.json",
          params: {
            ai_concept: {
              name: "Renamed Child",
              description: "Updated description",
              parent_id: parent.id,
            },
          }
      expect(response.status).to eq(200)
      expect(child.reload.name).to eq("Renamed Child")
      expect(child.parent_id).to eq(parent.id)

      put "/admin/plugins/discourse-ai/ai-concepts/#{child.id}.json",
          params: {
            ai_concept: {
              parent_id: other_retired.id,
            },
          }
      expect(response.status).to eq(422)
    end
  end

  describe "#update hierarchy" do
    it "returns the new ancestors after a concept is reparented" do
      grandparent = Fabricate(:inferred_concept, name: "Platform")
      parent = Fabricate(:inferred_concept, name: "Containers", parent: grandparent)
      concept = Fabricate(:inferred_concept, name: "Docker", parent: parent)

      put "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}.json",
          params: {
            ai_concept: {
              parent_id: grandparent.id,
            },
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["ancestors"].map { |ancestor| ancestor["id"] }).to eq(
        [grandparent.id],
      )
      expect(concept.reload.parent_id).to eq(grandparent.id)
    end
  end

  describe "#destroy" do
    it "destroys a concept and returns 204" do
      concept = Fabricate(:inferred_concept, name: "Temporary")

      delete "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}.json"

      expect(response.status).to eq(204)
      expect(InferredConcept.find_by(id: concept.id)).to be_nil
    end
  end

  describe "#merge" do
    it "losslessly merges source into target canonical concept" do
      source = Fabricate(:inferred_concept, name: "k8s", status: :candidate)
      target = Fabricate(:inferred_concept, name: "Kubernetes", status: :active)
      topic = Fabricate(:topic)
      InferredConceptTopic.create!(inferred_concept: source, topic: topic, relevance: 0.9)

      post "/admin/plugins/discourse-ai/ai-concepts/#{source.id}/merge.json",
           params: {
             target_concept_id: target.id,
           }

      expect(response.status).to eq(200)
      expect(source.reload).to be_retired
      expect(target.reload.topics).to contain_exactly(topic)
      expect(response.parsed_body["ai_concept"]["id"]).to eq(target.id)
    end

    it "rejects merging into self or retired targets" do
      concept = Fabricate(:inferred_concept, name: "Kubernetes", status: :active)
      retired = Fabricate(:inferred_concept, name: "Old", status: :retired)

      post "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}/merge.json",
           params: {
             target_concept_id: concept.id,
           }
      expect(response.status).to eq(422)

      post "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}/merge.json",
           params: {
             target_concept_id: retired.id,
           }
      expect(response.status).to eq(422)
    end
  end

  describe "#promote_to_tag" do
    fab!(:moderator)

    before { SiteSetting.tagging_enabled = true }

    it "rejects non-admin users including moderators" do
      concept = Fabricate(:inferred_concept, name: "Kubernetes", status: :active)

      [user, moderator].each do |non_admin|
        sign_in(non_admin)

        post "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}/promote-to-tag.json",
             params: {
               tag_name: "kubernetes",
             }
        expect(response.status).to eq(404)
      end
    end

    it "creates the tag, enqueues topic tagging in the background, and logs a staff action" do
      concept =
        Fabricate(
          :inferred_concept,
          name: "Service Mesh",
          description: "Traffic management",
          status: :active,
        )
      public_topic = Fabricate(:topic)
      deleted_topic = Fabricate(:topic, deleted_at: 1.day.ago)
      pm_topic = Fabricate(:private_message_topic)

      [public_topic, deleted_topic, pm_topic].each do |topic|
        InferredConceptTopic.create!(inferred_concept: concept, topic: topic)
      end

      expect do
        post "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}/promote-to-tag.json",
             params: {
               tag_name: "service-mesh",
               tag_description: "Service mesh topics",
             }
      end.to change { Jobs::PromoteInferredConceptToTag.jobs.size }.by(1)

      expect(response.status).to eq(201)
      json = response.parsed_body
      expect(json["tag"]["name"]).to eq("service-mesh")
      expect(json["tag"]["description"]).to eq("Service mesh topics")
      expect(json["eligible_topics_count"]).to eq(1)

      expect(
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "promote_ai_concept_to_tag",
        ).exists?,
      ).to eq(true)

      job_args = Jobs::PromoteInferredConceptToTag.jobs.last["args"].first.symbolize_keys
      Jobs::PromoteInferredConceptToTag.new.execute(job_args)

      tag = Tag.find(json["tag"]["id"])
      expect(public_topic.reload.tags).to contain_exactly(tag)
      expect(deleted_topic.tags).to be_empty
      expect(pm_topic.tags).to be_empty
    end

    it "returns 422 for non-string tag_name, duplicate tag name, retired concept, or disabled tagging" do
      concept = Fabricate(:inferred_concept, name: "Service Mesh", status: :active)
      retired = Fabricate(:inferred_concept, name: "Legacy VM", status: :retired)
      Fabricate(:tag, name: "existing-tag")

      post "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}/promote-to-tag.json",
           params: {
             tag_name: {
               nested: "invalid",
             },
           }
      expect(response.status).to eq(422)

      post "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}/promote-to-tag.json",
           params: {
             tag_name: "existing-tag",
           }
      expect(response.status).to eq(422)

      post "/admin/plugins/discourse-ai/ai-concepts/#{retired.id}/promote-to-tag.json",
           params: {
             tag_name: "legacy-vm",
           }
      expect(response.status).to eq(422)

      SiteSetting.tagging_enabled = false
      post "/admin/plugins/discourse-ai/ai-concepts/#{concept.id}/promote-to-tag.json",
           params: {
             tag_name: "service-mesh",
           }
      expect(response.status).to eq(422)
    end
  end

  describe "#curate" do
    it "enqueues the curation job when enabled and returns 422 when disabled" do
      expect do post "/admin/plugins/discourse-ai/ai-concepts/curate.json" end.to change {
        Jobs::CurateInferredConcepts.jobs.size
      }.by(1)
      expect(response.status).to eq(204)

      SiteSetting.inferred_concepts_enabled = false
      post "/admin/plugins/discourse-ai/ai-concepts/curate.json"
      expect(response.status).to eq(422)
    end
  end

  describe "#seed" do
    after { DiscourseAi::InferredConcepts::Seeder.reset_status! }

    it "enqueues the seed job, exposes seed_status in #index, and guards duplicate or disabled runs" do
      expect do post "/admin/plugins/discourse-ai/ai-concepts/seed.json" end.to change {
        Jobs::SeedInferredConcepts.jobs.size
      }.by(1)

      expect(response.status).to eq(200)
      expect(response.parsed_body["seed_status"]["status"]).to eq("queued")
      expect(response.parsed_body["seed_status"]["run_id"]).to be_present
      expect(Jobs::SeedInferredConcepts.jobs.last["args"].first["run_id"]).to eq(
        response.parsed_body["seed_status"]["run_id"],
      )

      get "/admin/plugins/discourse-ai/ai-concepts.json"
      expect(response.parsed_body["meta"]["seed_status"]["status"]).to eq("queued")

      post "/admin/plugins/discourse-ai/ai-concepts/seed.json"
      expect(response.status).to eq(422)

      DiscourseAi::InferredConcepts::Seeder.reset_status!
      SiteSetting.inferred_concepts_enabled = false
      post "/admin/plugins/discourse-ai/ai-concepts/seed.json"
      expect(response.status).to eq(422)
    end
  end

  describe "#activity" do
    fab!(:group)
    fab!(:member) { Fabricate(:user, groups: [group]) }
    fab!(:parent_concept) { Fabricate(:inferred_concept, name: "Getting started") }
    fab!(:child_concept) { Fabricate(:inferred_concept, name: "Wi-Fi", parent: parent_concept) }
    fab!(:topic)
    fab!(:post) { Fabricate(:post, topic: topic, user: member) }
    fab!(:other_post) { Fabricate(:post, topic: topic) }

    before do
      InferredConceptTopic.create!(inferred_concept: child_concept, topic: topic)
      TopicViewStat.create!(
        topic_id: topic.id,
        viewed_at: Time.zone.today,
        anonymous_views: 3,
        logged_in_views: 4,
      )
      PostTiming.create!(
        topic_id: topic.id,
        post_number: post.post_number,
        user_id: member.id,
        msecs: 1,
      )
      PostTiming.create!(
        topic_id: topic.id,
        post_number: post.post_number,
        user_id: user.id,
        msecs: 1,
      )
      ClassificationResult.create!(
        target: post,
        classification_type: "sentiment",
        model_used: DiscourseAi::Sentiment::PostClassification.active_model_name_for(:sentiment),
        classification: {
          positive: 0.8,
          neutral: 0.1,
          negative: 0.1,
        },
      )
    end

    def concept_row(id)
      response.parsed_body.dig("report", "data", "concepts").find { |row| row["id"] == id }
    end

    it "reports activity rolled up to ancestors, with group views from post reads" do
      get "/admin/reports/concept_activity.json"

      expect(response.status).to eq(200)
      expect(concept_row(parent_concept.id)).to include(
        "views" => 4,
        "posts" => 2,
        "classified" => 1,
        "positive" => 1,
        "topic_count" => 1,
      )
      expect(concept_row(child_concept.id)["views"]).to eq(4)

      get "/admin/reports/concept_activity.json",
          params: {
            filters: {
              group: group.id,
              metric: "posts",
            },
          }

      expect(concept_row(child_concept.id)).to include("views" => 1, "posts" => 1)
      expect(response.parsed_body.dig("report", "data", "metric")).to eq("posts")

      get "/admin/reports/concept_activity.json",
          params: {
            filters: {
              category: Fabricate(:category).id,
            },
          }

      expect(response.parsed_body.dig("report", "data", "concepts")).to be_empty
    end

    it "returns an empty map when inferred concepts are disabled" do
      SiteSetting.inferred_concepts_enabled = false

      get "/admin/reports/concept_activity.json"

      expect(response.parsed_body.dig("report", "data", "concepts")).to eq([])
    end

    it "only counts topics in categories the viewer can see" do
      topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

      get "/admin/reports/concept_activity.json"
      expect(concept_row(child_concept.id)["views"]).to eq(4)

      SiteSetting.suppress_secured_categories_from_admin = true
      get "/admin/reports/concept_activity.json"
      expect(response.parsed_body.dig("report", "data", "concepts")).to eq([])
    end

    # parity: plugin-ai.concepts.activity.access.admin-only
    it "is an admin-only report" do
      sign_in(Fabricate(:moderator))

      get "/admin/reports/concept_activity.json"
      expect(response.status).to eq(404)

      get "/admin/reports.json"
      expect(response.parsed_body["reports"].map { |r| r["type"] }).not_to include(
        "concept_activity",
      )
    end

    it "returns the most active concepts by the selected metric, with their ancestors" do
      other_concept = Fabricate(:inferred_concept, name: "Billing")
      other_topic = Fabricate(:topic)
      3.times { Fabricate(:post, topic: other_topic) }
      InferredConceptTopic.create!(inferred_concept: other_concept, topic: other_topic)
      TopicViewStat.create!(
        topic_id: other_topic.id,
        viewed_at: Time.zone.today,
        anonymous_views: 1,
        logged_in_views: 0,
      )
      stub_const(DiscourseAi::InferredConcepts::ActivityMap, "LIMIT", 1) do
        map = ->(metric) do
          DiscourseAi::InferredConcepts::ActivityMap.new(
            start_date: 1.day.ago,
            end_date: 1.day.from_now,
            guardian: admin.guardian,
            metric: metric,
          ).call
        end

        expect(map.call("views")[:concepts].map { |c| c[:id] }).to contain_exactly(
          parent_concept.id,
          child_concept.id,
        )
        expect(map.call("posts")[:concepts].map { |c| c[:id] }).to eq([other_concept.id])
      end
    end

    it "leaves out shared drafts" do
      SharedDraft.create!(topic: topic, category: Fabricate(:category))

      get "/admin/reports/concept_activity.json"
      expect(response.parsed_body.dig("report", "data", "concepts")).to eq([])

      get "/admin/plugins/discourse-ai/ai-concepts/activity.json",
          params: {
            concept_id: child_concept.id,
          }
      expect(response.parsed_body["participants"]).to eq([])
    end

    it "counts logged-in activity only and treats all-user groups as no group filter" do
      get "/admin/reports/concept_activity.json"
      expect(concept_row(child_concept.id)["views"]).to eq(4) # 3 anonymous views left out

      group_filter =
        response.parsed_body.dig("report", "available_filters").find { |f| f["id"] == "group" }
      expect(group_filter["default"]).to eq(Group::AUTO_GROUPS[:logged_in_users])
      choice_ids = group_filter["choices"].map { |c| c["id"] }
      expect(choice_ids.first).to eq(Group::AUTO_GROUPS[:logged_in_users])
      expect(choice_ids).to include(group.id)
      expect(choice_ids).not_to include(
        Group::AUTO_GROUPS[:everyone],
        Group::AUTO_GROUPS[:anonymous_users],
      )

      %i[everyone anonymous_users logged_in_users].each do |name|
        get "/admin/reports/concept_activity.json",
            params: {
              filters: {
                group: Group::AUTO_GROUPS[name],
              },
            }
        expect(concept_row(child_concept.id)["views"]).to eq(4)
      end
    end

    it "includes all levels of subcategories" do
      SiteSetting.max_category_nesting = 3
      parent = Fabricate(:category)
      child = Fabricate(:category, parent_category: parent)
      topic.update!(category: Fabricate(:category, parent_category: child))

      get "/admin/reports/concept_activity.json",
          params: {
            filters: {
              category: parent.id,
              include_subcategories: true,
            },
          }

      expect(concept_row(child_concept.id)["views"]).to eq(4)
    end

    # parity: plugin-ai.concepts.activity.on-dashboard
    it "can be mounted on the admin dashboard with preset filters" do
      provider = DiscourseAi::InferredConcepts::ActivityDashboardProvider
      identifier = provider.identifier_for({ "group" => group.id, "metric" => "posts" })

      # `post` is the fabricated post in this block, so use `process`.
      process :post,
              "/admin/dashboard/reports/mount.json",
              params: {
                source: provider.source_name,
                identifier: identifier,
              }
      expect(response.status).to eq(201)

      payload = provider.fetch_many([identifier], guardian: admin.guardian)[identifier]
      expect(payload[:metric]).to eq("posts")
      expect(payload[:concepts].find { |row| row[:id] == child_concept.id }[:views]).to eq(1)
      expect(
        provider.resolve_many(
          [identifier, "group=-999", "group=#{Group::AUTO_GROUPS[:anonymous_users]}", "bogus=1"],
          guardian: admin.guardian,
        ).keys,
      ).to eq([identifier])
    end

    it "returns top topics and ranked participants for a concept and its descendants" do
      PostActionCreator.like(user, other_post)
      # An emoji reaction on a post the user already liked counts once.
      Fabricate(
        :reaction_user,
        reaction: Fabricate(:reaction, post: other_post),
        user: user,
        post: other_post,
        skip_post_action: true,
      )
      reactor = Fabricate(:user)
      Fabricate(
        :reaction_user,
        reaction: Fabricate(:reaction, post: post),
        user: reactor,
        post: post,
        skip_post_action: true,
      )

      get "/admin/plugins/discourse-ai/ai-concepts/activity.json",
          params: {
            concept_id: parent_concept.id,
          }

      expect(response.parsed_body.dig("top_topics", "views").map { |t| t["id"] }).to eq([topic.id])
      expect(response.parsed_body["participants"].map { |p| p["username"] }).to eq(
        [member.username, other_post.user.username, user.username, reactor.username],
      )
      expect(response.parsed_body["participants_count"]).to eq(4)
      expect(response.parsed_body["participants"][2]).to include(
        "posts" => 0,
        "reactions" => 1,
        "reads" => 1,
      )

      get "/admin/plugins/discourse-ai/ai-concepts/activity.json",
          params: {
            concept_id: parent_concept.id,
            participants_offset: 1,
            participants_limit: 1,
          }

      expect(response.parsed_body.keys).to contain_exactly("participants", "participants_count")
      expect(response.parsed_body["participants"].map { |p| p["username"] }).to eq(
        [other_post.user.username],
      )
      expect(response.parsed_body["participants_count"]).to eq(4)

      get "/admin/plugins/discourse-ai/ai-concepts/activity.json",
          params: {
            concept_id: parent_concept.id,
            group: group.id,
          }

      expect(response.parsed_body["participants"].map { |p| p["username"] }).to eq(
        [member.username],
      )
    end

    it "is admin only" do
      sign_in(user)
      get "/admin/plugins/discourse-ai/ai-concepts/activity.json"
      expect(response.status).to eq(404)
    end
  end

  describe "#tree" do
    fab!(:root) { Fabricate(:inferred_concept, name: "Infrastructure") }
    fab!(:child) { Fabricate(:inferred_concept, name: "Kubernetes", parent: root) }

    it "returns every non-retired concept as a flat node with its usage" do
      retired = Fabricate(:inferred_concept, name: "Legacy VM", status: :retired)
      InferredConceptTopic.create!(inferred_concept: child, topic: Fabricate(:topic))
      InferredConceptPost.create!(inferred_concept: child, post: Fabricate(:post))

      get "/admin/plugins/discourse-ai/ai-concepts/tree.json"

      expect(response.status).to eq(200)
      nodes = response.parsed_body["nodes"]
      expect(nodes.map { |node| node["id"] }).to contain_exactly(root.id, child.id)
      expect(nodes.find { |node| node["id"] == child.id }).to eq(
        "id" => child.id,
        "name" => "Kubernetes",
        "slug" => child.slug,
        "status" => "active",
        "aliases" => [],
        "parent_id" => root.id,
        "topics_count" => 1,
        "usage_count" => 2,
        "usage_inversion" => false,
      )
      expect(response.parsed_body["meta"]).to eq(
        "max_depth" => DiscourseAi::InferredConcepts::Hierarchy::MAX_AUTO_DEPTH,
      )
    end

    it "flags a concept used far more than its parent with the curation rule" do
      Fabricate
        .times(DiscourseAi::InferredConcepts::Hierarchy::INVERSION_MIN_USAGE, :topic)
        .each { |topic| InferredConceptTopic.create!(inferred_concept: child, topic: topic) }

      get "/admin/plugins/discourse-ai/ai-concepts/tree.json"

      inversions =
        response.parsed_body["nodes"].to_h { |node| [node["id"], node["usage_inversion"]] }
      expect(inversions).to eq(root.id => false, child.id => true)
    end

    it "denies access to non-admins" do
      sign_in(user)

      get "/admin/plugins/discourse-ai/ai-concepts/tree.json"

      expect(response.status).to eq(404)
    end
  end

  describe "client translations" do
    it "keeps secrets.modal and concepts keys under their expected scopes" do
      expect(I18n.t("js.discourse_ai.secrets.modal.title")).to eq("Create new credential")
      expect(I18n.t("js.discourse_ai.concepts.short_title")).to eq("Concepts")
    end
  end
end
