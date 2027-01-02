# frozen_string_literal: true

RSpec.describe JsonApiKit::Request::Inputs do
  subject(:inputs) { described_class.new(request, resource:, **options) }

  let(:options) { {} }
  let(:request) { instance_double(ActionDispatch::Request, **request_attributes) }
  let(:request_attributes) { { query_parameters: parameters, raw_post: json, path_parameters: {} } }
  let(:parameters) { { "fields" => { "topics" => "title" } } }
  let(:document) { { "data" => { "type" => "topics", "attributes" => { "title" => "A topic" } } } }
  let(:json) { document.to_json }
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title
      sort :title
    end
  end
  let(:resource) { resource_class.new(guardian: Guardian.new) }

  describe ".new" do
    context "when the query and body are invalid" do
      let(:parameters) { { "unsupported" => true } }
      let(:json) { "{" }

      it "rejects the query before parsing the body" do
        expect { inputs }.to raise_error(JsonApiKit::Request::Invalid, /unsupported/)
      end
    end

    context "when query_input is Request::Input::Empty" do
      let(:options) { { query_input: JsonApiKit::Request::Input::Empty } }

      it "rejects query parameters" do
        expect { inputs }.to raise_error(
          JsonApiKit::Request::Invalid,
          "There is no parameter named fields.",
        )
      end
    end

    context "when query_input is defaulted" do
      let(:parameters) { { "sort" => "title" } }

      it "uses individual query validation" do
        expect { inputs }.to raise_error(
          JsonApiKit::Request::Invalid,
          "There is no parameter named sort.",
        )
      end
    end
  end

  describe "#query" do
    subject(:query) { inputs.query }

    it "leaves the request body unread" do
      query
      expect(request).not_to have_received(:raw_post)
    end

    context "when the body is not valid JSON" do
      let(:json) { "{" }

      it "supplies the query without parsing the body" do
        expect(query.to_h[:fields]).to eq("topics" => ["title"])
      end
    end
  end

  describe "#body" do
    subject(:body) { inputs.body }

    it "supplies the validated document" do
      expect(body.to_h).to eq(document)
    end

    context "when body is Request::Body::Update" do
      let(:options) { { body: JsonApiKit::Request::Body::Update } }
      let(:request_attributes) { super().merge(path_parameters: { id: "42" }) }
      let(:document) { super().deep_merge("data" => { "id" => "42" }) }

      it "passes the route identifier to the update body reader" do
        expect(body.to_h).to eq(document)
      end
    end

    context "when body is Request::Body::Empty" do
      let(:options) { { body: JsonApiKit::Request::Body::Empty } }
      let(:json) { "{" }

      it "leaves the request body unread" do
        body
        expect(request).not_to have_received(:raw_post)
      end
    end

    context "when the body is not valid JSON" do
      let(:json) { "{" }

      it "rejects the body when requested" do
        expect { body }.to raise_error(JsonApiKit::Request::Body::Unreadable)
      end
    end

    context "when the document has an invalid structure" do
      let(:document) { super().merge("data" => []) }

      it "rejects the document" do
        expect { body }.to raise_error(JsonApiKit::Request::Invalid, /data must be an object/)
      end
    end
  end
end
