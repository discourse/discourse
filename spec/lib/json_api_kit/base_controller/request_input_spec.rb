# frozen_string_literal: true

RSpec.describe JsonApiKit::BaseController::RequestInput do
  describe ".transition_action" do
    subject(:declare_transition) { controller.transition_action(*names) }

    let(:parent) { Class.new(JsonApiKit::BaseController) }
    let(:controller) { Class.new(parent) }
    let(:names) { [:restore] }

    it "records the declared action as a transition" do
      expect { declare_transition }.to change(controller, :declared_actions).to(
        "restore" => :transition,
      )
    end

    context "when multiple actions are declared" do
      let(:names) { %i[restore archive] }

      it "records all declared actions as transitions" do
        expect { declare_transition }.to change(controller, :declared_actions).to(
          "restore" => :transition,
          "archive" => :transition,
        )
      end
    end

    context "when a parent controller declares a transition action" do
      before { parent.transition_action :publish }

      it "inherits parent declarations" do
        expect { declare_transition }.to change(controller, :declared_actions).from(
          "publish" => :transition,
        ).to("publish" => :transition, "restore" => :transition)
      end

      it "does not mutate the parent" do
        expect { declare_transition }.not_to change(parent, :declared_actions)
      end
    end
  end
end
