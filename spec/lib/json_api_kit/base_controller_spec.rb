# frozen_string_literal: true

RSpec.describe JsonApiKit::BaseController do
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
    end
  end
  let(:parent) do
    owner_resource = resource_class
    Class.new(described_class) { resource owner_resource }
  end
  let(:controller) { Class.new(parent) }

  describe ".transition_action" do
    subject(:declare_transition) { controller.transition_action(*names) }

    let(:names) { %i[restore archive] }

    it "classifies each declared action as a transition" do
      declare_transition
      expect(names.map { controller.operation_for(it, http_method: "POST") }).to all(
        eq(JsonApiKit::Operation::Transition.new(resource: resource_class)),
      )
    end

    context "when a parent controller declares a transition action" do
      let(:names) { [:restore] }

      before { parent.transition_action :publish }

      it "inherits parent transition declarations" do
        declare_transition
        expect(controller.operation_for(:publish, http_method: "POST")).to eq(
          JsonApiKit::Operation::Transition.new(resource: resource_class),
        )
      end

      it "does not mutate the parent" do
        declare_transition
        expect(parent.operation_for(:restore, http_method: "POST")).to eq(
          JsonApiKit::Operation::Create.new(resource: resource_class),
        )
      end
    end
  end

  describe ".operation_for" do
    subject(:operation) { controller.operation_for("index", http_method: "GET") }

    it { is_expected.to eq(JsonApiKit::Operation::Collection.new(resource: resource_class)) }
  end
end
