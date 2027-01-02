# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::PathItem do
  let(:show) { operation("get", "GET /topics/:id (TopicsController#show)") }
  let(:update) { operation("patch", "PATCH /topics/:id (TopicsController#update)") }
  let(:duplicate) { operation("get", "GET /topics/:id (OtherController#show)") }
  let(:conflict) do
    operation(
      "delete",
      "DELETE /topics/:topic_id (TopicsController#destroy)",
      template: "/topics/{topic_id}",
    )
  end

  def operation(method_key, source, template: "/topics/{id}")
    instance_double(
      JsonApiKit::OpenApi::Operation,
      path_template: template,
      method_key:,
      source:,
      to_h: {
        "summary" => source,
      },
    )
  end

  describe ".new" do
    subject(:path_item) { described_class.new(operations) }

    context "when the templates use different parameter names" do
      let(:operations) { [show, conflict] }

      it "names both sources in the template collision" do
        expect { path_item }.to raise_error(
          JsonApiKit::OpenApi::Document::Collision,
          "conflicting path templates for the same shape: #{show.source} and #{conflict.source}.",
        )
      end
    end

    context "when two operations use the same HTTP method" do
      let(:operations) { [show, duplicate] }

      it "names both sources in the duplicate endpoint error" do
        expect { path_item }.to raise_error(
          JsonApiKit::OpenApi::Document::Collision,
          "duplicate endpoint for GET /topics/{id}: #{show.source} and #{duplicate.source}.",
        )
      end
    end
  end

  describe "#to_h" do
    subject(:path_item_hash) { described_class.new(operations).to_h }

    let(:restore) { operation("post", "POST /topics/:id (TopicsController#restore)") }
    let(:destroy) { operation("delete", "DELETE /topics/:id (TopicsController#destroy)") }
    let(:operations) { [destroy, update, restore, show] }

    it "orders operations by HTTP method" do
      expect(path_item_hash.keys).to eq(%w[get post patch delete])
    end

    it "maps each method to its operation" do
      expect(path_item_hash).to eq(
        "get" => show.to_h,
        "post" => restore.to_h,
        "patch" => update.to_h,
        "delete" => destroy.to_h,
      )
    end
  end
end
