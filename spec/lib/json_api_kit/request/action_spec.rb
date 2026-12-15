# frozen_string_literal: true

RSpec.describe JsonApiKit::Request::Action do
  subject(:action) { described_class.new(request:, resource:, kind:) }

  let(:request) { instance_double(ActionDispatch::Request, request_method:) }
  let(:request_method) { "POST" }
  let(:resource) { instance_double(JsonApiKit::Resource) }
  let(:kind) { nil }

  describe "#kind" do
    subject(:resolved_kind) { action.kind }

    context "when the request uses GET" do
      let(:request_method) { "GET" }

      it { is_expected.to eq(:read) }
    end

    context "when the request uses POST" do
      let(:request_method) { "POST" }

      it { is_expected.to eq(:create) }
    end

    context "when the request uses PATCH" do
      let(:request_method) { "PATCH" }

      it { is_expected.to eq(:update) }
    end

    context "when the request uses DELETE" do
      let(:request_method) { "DELETE" }

      it { is_expected.to eq(:delete) }
    end

    context "when the request uses an unmapped HTTP method" do
      let(:request_method) { "HEAD" }

      it { is_expected.to eq(:read) }
    end

    context "when an explicit kind is provided" do
      let(:kind) { :transition }

      it { is_expected.to eq(:transition) }
    end
  end
end
