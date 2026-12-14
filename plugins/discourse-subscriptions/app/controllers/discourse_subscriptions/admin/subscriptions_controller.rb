# frozen_string_literal: true

module DiscourseSubscriptions
  module Admin
    class SubscriptionsController < ::Admin::AdminController
      requires_plugin PLUGIN_NAME

      include DiscourseSubscriptions::Stripe
      include DiscourseSubscriptions::Group

      PAGE_LIMIT = 10

      def index
        subscription_ids = Subscription.all.pluck(:external_id)
        subscriptions = { has_more: false, data: [], length: 0, last_record: params[:last_record] }

        if subscription_ids.present? && is_stripe_configured?
          while subscriptions[:length] < PAGE_LIMIT
            current_set = get_subscriptions(subscriptions[:last_record])

            until valid_subscriptions =
                    find_valid_subscriptions(current_set[:data], subscription_ids)
              current_set = get_subscriptions(current_set[:data].last)
              break if current_set[:has_more] == false
            end

            subscriptions[:data] = subscriptions[:data].concat(valid_subscriptions.to_a)
            subscriptions[:last_record] = current_set[:data].last[:id] if current_set[
              :data
            ].present?
            subscriptions[:length] = subscriptions[:data].length
            subscriptions[:has_more] = current_set[:has_more]
            break if subscriptions[:has_more] == false
          end
        elsif !is_stripe_configured?
          subscriptions = nil
        end

        render_json_dump subscriptions
      rescue DiscourseSubscriptions::Stripe::InvalidRequestError => e
        render_json_error e.message
      end

      def destroy
        params.require(:id)
        begin
          refund_subscription(params[:id]) if ActiveModel::Type::Boolean.new.cast(params[:refund])
          subscription =
            DiscourseSubscriptions::Stripe::Subscription.cancel(
              params[:id],
              {},
              stripe_request_opts,
            )

          customer =
            Customer.find_by(
              product_id: subscription[:plan][:product],
              customer_id: subscription[:customer],
            )

          if customer
            user = ::User.find(customer.user_id)
            group = plan_group(subscription[:plan])
            group.remove(user) if group
          end

          render_json_dump subscription
        rescue DiscourseSubscriptions::Stripe::InvalidRequestError => e
          render_json_error e.message
        end
      end

      private

      def get_subscriptions(start)
        DiscourseSubscriptions::Stripe::Subscription.list(
          {
            expand: ["data.plan.product"],
            limit: PAGE_LIMIT,
            starting_after: start,
            status: "all",
          },
          stripe_request_opts,
        )
      end

      def find_valid_subscriptions(data, ids)
        valid = data.select { |sub| ids.include?(sub[:id]) }
        valid.empty? ? nil : valid
      end

      # this will only refund the most recent subscription payment
      def refund_subscription(subscription_id)
        subscription =
          DiscourseSubscriptions::Stripe::Subscription.retrieve(
            subscription_id,
            stripe_request_opts,
          )
        invoice =
          DiscourseSubscriptions::Stripe::Invoice.retrieve(
            subscription[:latest_invoice],
            stripe_request_opts,
          ) if subscription[:latest_invoice]
        payment_intent = invoice[:payment_intent] if invoice[:payment_intent]

        DiscourseSubscriptions::Stripe::Refund.create(
          { payment_intent: payment_intent },
          stripe_request_opts,
        )
      end
    end
  end
end
