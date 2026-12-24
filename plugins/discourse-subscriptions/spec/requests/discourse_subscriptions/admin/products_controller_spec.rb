# frozen_string_literal: true

RSpec.describe DiscourseSubscriptions::Admin::ProductsController do
  before { SiteSetting.discourse_subscriptions_enabled = true }

  it "is a subclass of AdminController" do
    expect(DiscourseSubscriptions::Admin::ProductsController < ::Admin::AdminController).to eq(true)
  end

  describe "#index" do
    context "when unauthenticated" do
      it "does not list the products" do
        ::Stripe::Product.expects(:list).never
        get "/s/admin/products.json"
        expect(response.status).to eq(404)
      end
    end

    context "when authenticated" do
      let(:admin) { Fabricate(:admin) }

      before do
        SiteSetting.discourse_subscriptions_secret_key = "secret-key"
        sign_in(admin)
      end

      it "gets the empty products" do
        SiteSetting.discourse_subscriptions_public_key = "public-key"
        get "/s/admin/products.json"
        expect(response.parsed_body).to be_empty
      end
    end
  end

  describe "#create" do
    context "when unauthenticated" do
      it "does not create the product" do
        ::Stripe::Product.expects(:create).never
        post "/s/admin/products.json"
        expect(response.status).to eq(404)
      end
    end

    context "when authenticated" do
      let(:admin) { Fabricate(:admin) }

      before do
        SiteSetting.discourse_subscriptions_secret_key = "secret-key"
        sign_in(admin)
      end

      it "is of product type service" do
        ::Stripe::Product.expects(:create).with(
          has_entry(:type, "service"),
          DiscourseSubscriptions::Stripe.request_opts,
        )
        post "/s/admin/products.json", params: {}
      end

      it "has a name" do
        ::Stripe::Product.expects(:create).with(
          has_entry(:name, "Jesse Pinkman"),
          DiscourseSubscriptions::Stripe.request_opts,
        )
        post "/s/admin/products.json", params: { name: "Jesse Pinkman" }
      end

      it "has an active attribute" do
        ::Stripe::Product.expects(:create).with(
          has_entry(active: "false"),
          DiscourseSubscriptions::Stripe.request_opts,
        )
        post "/s/admin/products.json", params: { active: "false" }
      end

      it "has a statement descriptor" do
        ::Stripe::Product.expects(:create).with(
          has_entry(statement_descriptor: "Blessed are the cheesemakers"),
          DiscourseSubscriptions::Stripe.request_opts,
        )
        post "/s/admin/products.json",
             params: {
               statement_descriptor: "Blessed are the cheesemakers",
             }
      end

      it "has no statement descriptor if empty" do
        ::Stripe::Product
          .expects(:create)
          .with(has_key(:statement_descriptor), DiscourseSubscriptions::Stripe.request_opts)
          .never
        post "/s/admin/products.json", params: { statement_descriptor: "" }
      end

      it "has metadata" do
        ::Stripe::Product.expects(:create).with(
          has_entry(
            metadata: {
              description: "Oi, I think he just said bless be all the bignoses!",
              repurchaseable: "false",
            },
          ),
          DiscourseSubscriptions::Stripe.request_opts,
        )

        post "/s/admin/products.json",
             params: {
               metadata: {
                 description: "Oi, I think he just said bless be all the bignoses!",
                 repurchaseable: "false",
               },
             }
      end
    end
  end

  describe "#show" do
    context "when unauthenticated" do
      it "does not show the product" do
        ::Stripe::Product.expects(:retrieve).never
        get "/s/admin/products/prod_qwerty123.json"
        expect(response.status).to eq(404)
      end
    end

    context "when authenticated" do
      let(:admin) { Fabricate(:admin) }

      before do
        SiteSetting.discourse_subscriptions_secret_key = "secret-key"
        sign_in(admin)
      end

      it "retrieves the product" do
        ::Stripe::Product.expects(:retrieve).with(
          "prod_walterwhite",
          DiscourseSubscriptions::Stripe.request_opts,
        )
        get "/s/admin/products/prod_walterwhite.json"
      end
    end
  end

  describe "#update" do
    context "when unauthenticated" do
      it "does not update the product" do
        ::Stripe::Product.expects(:update).never
        put "/s/admin/products/prod_qwerty123.json"
        expect(response.status).to eq(404)
      end
    end

    context "when authenticated" do
      let(:admin) { Fabricate(:admin) }

      before do
        SiteSetting.discourse_subscriptions_secret_key = "secret-key"
        sign_in(admin)
      end

      it "updates the product" do
        ::Stripe::Product.expects(:update).with(
          "prod_walterwhite",
          anything,
          DiscourseSubscriptions::Stripe.request_opts,
        )
        patch "/s/admin/products/prod_walterwhite.json", params: {}
      end
    end
  end

  describe "#destroy" do
    context "when unauthenticated" do
      it "does not delete the product" do
        ::Stripe::Product.expects(:delete).never
        delete "/s/admin/products/u2.json"
        expect(response.status).to eq(404)
      end
    end

    context "when authenticated" do
      let(:admin) { Fabricate(:admin) }

      before do
        SiteSetting.discourse_subscriptions_secret_key = "secret-key"
        sign_in(admin)
      end

      describe "delete" do
        it "deletes the product" do
          ::Stripe::Product.expects(:delete).with(
            "prod_walterwhite",
            anything,
            DiscourseSubscriptions::Stripe.request_opts,
          )
          delete "/s/admin/products/prod_walterwhite.json"
        end
      end
    end
  end
end
