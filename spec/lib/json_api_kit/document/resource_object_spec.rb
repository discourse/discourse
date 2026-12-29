# frozen_string_literal: true

RSpec.describe JsonApiKit::Document::ResourceObject do
  subject(:resource_object) { described_class.new(record, client:, fieldsets:, meta:) }

  fab!(:topic) { Fabricate(:topic, title: "A row a document renders") }
  let(:edition) { JsonApiKit::Edition.current }
  let(:client) { JsonApiKit::Client.new(guardian:, edition:, urls:) }
  let(:fieldsets) { JsonApiKit::Request::Fieldsets.parse({}) }
  let(:guardian) { Guardian.new }
  let(:resource) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title
    end
  end
  let(:fields) { resource.fields(guardian:) }
  let(:row) { JsonApiKit::Adapters::ActiveRecord::Pagination::Row.new(record: topic, segment: nil) }
  let(:record) { JsonApiKit::Record.new(row, fields, type: "topics") }
  let(:meta) { {} }
  let(:urls) do
    JsonApiKit::Urls.new(base: "https://example.com/api", current: "https://example.com/api/topics")
  end

  describe "#to_h" do
    it "renders the type, the id and the attributes" do
      expect(resource_object.to_h).to eq(
        type: "topics",
        id: topic.id.to_s,
        attributes: {
          "title" => topic.title,
        },
        links: {
          self: "https://example.com/api/topics/#{topic.id}",
        },
      )
    end

    context "when a caller gives it meta" do
      let(:meta) { { page: { cursor: "the-cursor" } } }

      it "renders the meta" do
        expect(resource_object.to_h[:meta]).to eq(page: { cursor: "the-cursor" })
      end
    end

    context "with a namespace" do
      let(:record) do
        JsonApiKit::Record.new(row, fields, type: "topics", namespace: "data-explorer")
      end

      it "renders the self link under it" do
        expect(resource_object.to_h[:links]).to eq(
          self: "https://example.com/api/data-explorer/topics/#{topic.id}",
        )
      end
    end

    context "when the record is not addressable" do
      let(:record) { JsonApiKit::Record.new(row, fields, type: "topics", addressable: false) }

      it "omits links" do
        expect(resource_object.to_h).not_to have_key(:links)
      end
    end

    context "when a fieldset holds some of the attributes" do
      let(:resource) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :topics
          attribute :title
          attribute :closed
        end
      end
      let(:fieldsets) { JsonApiKit::Request::Fieldsets.parse("topics" => "closed") }

      it "renders those attributes only" do
        expect(resource_object.to_h[:attributes]).to eq("closed" => false)
      end
    end

    context "when the record holds no attribute" do
      let(:fields) { resource.fields(["secrets"], guardian:) }

      it "renders no attributes" do
        expect(resource_object.to_h).not_to have_key(:attributes)
      end
    end

    context "when the record holds a relationship" do
      let(:record) do
        JsonApiKit::Record.new(row, fields, type: "topics", relationships: { "user" => linkage })
      end
      let(:linkage) { JsonApiKit::Linkage::ToOne.new([author_record]) }
      let(:author_record) do
        JsonApiKit::Record.new(
          JsonApiKit::Adapters::ActiveRecord::Pagination::Row.new(record: topic.user, segment: nil),
          users_resource.fields(guardian:),
          type: "users",
        )
      end
      let(:users_resource) do
        Class.new(JsonApiKit::Resource) do
          model User
          type :users
        end
      end

      before { allow(JsonApiKit::Document::RelationshipObject).to receive(:new).and_call_original }

      context "when the relationship has a historical name" do
        let(:edition) { JsonApiKit::Edition.for(JsonApiKit::Timeline::FIRST_RELEASE) }
        let(:version_change) do
          Class
            .new(JsonApiKit::VersionChange) do
              resource :topics do
                renamed_relationship from: :author, to: :user
              end
            end
            .new(__FILE__)
        end

        before do
          allow(JsonApiKit::VersionChanges.core).to receive(:after).and_return([version_change])
        end

        it "uses the current name in the relationship's URL" do
          expect(resource_object.to_h.dig(:relationships, "author", :links, :related)).to eq(
            "https://example.com/api/topics/#{topic.id}/user",
          )
        end
      end

      it "renders the relationship under its own name" do
        expect(resource_object.to_h[:relationships].keys).to eq(["user"])
      end

      it "renders the linkage the record holds" do
        resource_object.to_h

        expect(JsonApiKit::Document::RelationshipObject).to have_received(:new).with(
          linkage,
          client:,
          owner: record,
          name: "user",
        )
      end
    end

    context "when the record holds a relationship to many records" do
      fab!(:post)
      let(:posts_resource) do
        Class.new(JsonApiKit::Resource) do
          model Post
          type :posts
        end
      end
      let(:post_record) do
        JsonApiKit::Record.new(
          JsonApiKit::Adapters::ActiveRecord::Pagination::Row.new(record: post, segment: nil),
          posts_resource.fields(guardian:),
          type: "posts",
        )
      end
      let(:page) { JsonApiKit::Records::Page.new(JsonApiKit::Records.new([post_record]), nil) }
      let(:linkage) { JsonApiKit::Linkage::ToMany.new(page) }
      let(:record) do
        JsonApiKit::Record.new(row, fields, type: "topics", relationships: { "posts" => linkage })
      end

      it "renders every record it links to" do
        expect(resource_object.to_h[:relationships]["posts"][:data]).to eq(
          [{ type: "posts", id: post.id.to_s }],
        )
      end
    end
  end
end
