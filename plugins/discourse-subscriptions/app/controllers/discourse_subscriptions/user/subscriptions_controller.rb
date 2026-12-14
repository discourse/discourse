# frozen_string_literal: true

module DiscourseSubscriptions
  module User
    class SubscriptionsController < ::ApplicationController
      include DiscourseSubscriptions::Stripe
      include DiscourseSubscriptions::Group

      requires_plugin PLUGIN_NAME

      before_action :find_subscription, only: %i[update destroy]
      requires_login

      def index
        customer = Customer.where(user_id: current_user.id)
        customer_ids = customer.map { |c| c.id } if customer
        stripe_customer_ids = customer.map { |c| c.customer_id }.uniq if customer
        subscription_ids =
          Subscription.where("customer_id in (?)", customer_ids).pluck(:external_id) if customer_ids

        subscriptions = []

        if subscription_ids
          prices = []
          price_params = { limit: 100, expand: ["data.product"] }
          loop do
            response = DiscourseSubscriptions::Stripe::Price.list(price_params, stripe_request_opts)
            prices.concat(response[:data])
            break unless response[:has_more]
            price_params[:starting_after] = response[:data].last.id
          end
          all_subscriptions = []

          stripe_customer_ids.each do |stripe_customer_id|
            customer_subscriptions =
              DiscourseSubscriptions::Stripe::Subscription.list(
                { customer: stripe_customer_id, status: "all" },
                stripe_request_opts,
              )
            all_subscriptions.concat(customer_subscriptions[:data])
          end

          subscriptions = all_subscriptions.select { |sub| subscription_ids.include?(sub[:id]) }
          subscriptions.map! do |subscription|
            plan = prices.find { |p| p[:id] == subscription[:items][:data][0][:price][:id] }
            subscription.to_h.except!(:plan)
            subscription.to_h.merge(plan: plan, product: plan[:product].to_h.slice(:id, :name))
          end
        end

        render_json_dump subscriptions
      rescue DiscourseSubscriptions::Stripe::InvalidRequestError => e
        render_json_error e.message
      end

      def destroy
        # we cancel but don't remove until the end of the period
        # full removal is done via webhooks

        subscription =
          DiscourseSubscriptions::Stripe::Subscription.update(
            params[:id],
            { cancel_at_period_end: true },
            stripe_request_opts,
          )

        if subscription
          render_json_dump subscription
        else
          render_json_error I18n.t("discourse_subscriptions.customer_not_found")
        end
      rescue DiscourseSubscriptions::Stripe::InvalidRequestError => e
        render_json_error e.message
      end

      def update
        params.require(:payment_method)

        begin
          attach_method_to_customer(@subscription.customer_id, params[:payment_method])
          DiscourseSubscriptions::Stripe::Subscription.update(
            params[:id],
            { default_payment_method: params[:payment_method] },
            stripe_request_opts,
          )
          render json: success_json
        rescue DiscourseSubscriptions::Stripe::InvalidRequestError
          render_json_error I18n.t("discourse_subscriptions.card.invalid")
        end
      end

      private

      def attach_method_to_customer(customer_id, method)
        customer = Customer.find(customer_id)
        DiscourseSubscriptions::Stripe::PaymentMethod.attach(
          method,
          { customer: customer.customer_id },
          stripe_request_opts,
        )
      end

      def find_subscription
        @subscription ||=
          Subscription.joins(:customer).find_by(
            external_id: params[:id],
            customer: {
              user_id: current_user.id,
            },
          )

        if @subscription.nil?
          render_json_error I18n.t("discourse_subscriptions.subscription_not_found"),
                            status: 404 and return
        end
      end
    end
  end
end
